extends Node3D
## Postava (serverová / offline) – autonomní agent s potřebami, náladou, rysy, vztahy a pamětí.
## Logika běží v herních minutách (GameClock.time_advanced) a jen tam, kde je autorita
## (offline hra nebo server). Klienti v multiplayeru vidí jen SimPuppet, který dostává
## stav přes vlastnosti `net_*` (MultiplayerSynchronizer).
## Hráč může postavě zadávat příkazy (`command`) – validaci dělá NetSession.

const TraumaMemoryScript := preload("res://scripts/sim/trauma_memory.gd")
const Needs := preload("res://scripts/sim/needs.gd")
const Mood := preload("res://scripts/sim/mood.gd")
const Traits := preload("res://scripts/sim/traits.gd")
const Planner := preload("res://scripts/sim/utility_planner.gd")
const ActionLibrary := preload("res://scripts/sim/action_library.gd")
const SimVisual := preload("res://scripts/sim/sim_visual.gd")
const DiningDetour := preload("res://scripts/world/dining_detour.gd")
const LotNav := preload("res://scripts/world/lot_nav.gd")
## B3: jak dlouho (herní minuty) si postava pamatuje, že k předmětu se kvůli zdem nedá dojít.
const NAV_BLOCK_MINUTES := 120.0
const NAV_BLOCK_MAX := 32
## B4b: zamčené dveře – o kolik klesne vztah k tomu, kdo se zamkl, a jak často (herní minuty) na osobu.
const LOCKOUT_REL := 2.0
const LOCKOUT_COOLDOWN := 360.0
const LOCKOUT_HEAR_DIST := 10.0
## B4b-2: po „moment, jsem ve sprše“ to postava zkusí znovu za tuhle dobu (herní minuty).
const KNOCK_WAIT_MINUTES := 25.0
const MentalState := preload("res://scripts/sim/mental_state.gd")
const PsycheModel := preload("res://scripts/psyche/psyche_model.gd")
const RelLedger := preload("res://scripts/sim/rel_ledger.gd")
const Grammar := preload("res://scripts/core/grammar_cs.gd")
const SensoryProfile := preload("res://scripts/sim/sensory_profile.gd")
const Vigilance := preload("res://scripts/sim/vigilance.gd")
const RejectionResponse := preload("res://scripts/sim/rejection_response.gd")
const EmotionalState := preload("res://scripts/sim/emotional_state.gd")
const IntimacyState := preload("res://scripts/sim/intimacy_state.gd")
const AdultIntimacy := preload("res://scripts/sim/adult_intimacy_action.gd")
const SocialPressure := preload("res://scripts/sim/social_pressure.gd")
const SensitivePrivacyMask := preload("res://scripts/sim/sensitive_privacy_mask.gd")
const PsycheExt := preload("res://scripts/sim/psyche_ext.gd")
const ColdWar := preload("res://scripts/sim/cold_war.gd")
const Romance := preload("res://scripts/sim/romance.gd")
const Infidelity := preload("res://scripts/sim/infidelity.gd")
const Rivalry := preload("res://scripts/sim/rivalry.gd")
## (a) Zúžené volby pod úzkostí – stupně těžkosti sociálních příkazů hráče, zaseknutí, příprava.
const ChoiceStrain := preload("res://scripts/sim/choice_strain.gd")
## Volitelné externí rozhodování sociálních interakcí (experiment FCCS, jen headless test).
static var social_oracle = null

signal action_started(sim: Node3D, action: Dictionary)
signal action_finished(sim: Node3D, action_id: String, interrupted: bool)
signal memory_added(sim: Node3D, text: String)
## Sociální událost (pro zvuk/UI): positive = příjemný hovor, milestone = změna úrovně vztahu.
signal social_event(sim: Node3D, positive: bool, milestone: bool)
## Začátek/konec panické ataky (pro UI a statistiky; ostatní to vidí jen jako akci).
signal panic_changed(sim: Node3D, active: bool)
## Běžný rozhovor skončil (ne urážka/omluva/svěření): info = {success, avg_mood, complaint,
## deescalated, p} – statistiky domácnosti (HouseholdDynamics) a později HUD.
signal conversation(sim: Node3D, partner: Node3D, info: Dictionary)
## Offline local audio presentation only; NEVER serialized or replicated as private emotions.
signal crying_changed(sim: Node3D, active: bool)
## A new public speech-bubble line (the same text other players see via net_speech). Local
## presentation only (character voices / TTS); carries no private state.
signal speech_started(sim: Node3D, text: String)
## Locally-authorized, opt-in non-graphic notice, NEVER an RPC/public snapshot.
signal private_sensitive_event_notice(text: String)

enum State { IDLE, WALKING, ACTING }

const WALK_SPEED := 3.0  # metrů za herní minutu
const ARRIVE_DIST := 0.3
const MAX_WALK_MINUTES := 45.0
const MAX_MEMORIES := 40
const SOCIAL_TALK_DIST := 1.0
const MEMORABLE_STRENGTH := 14.0
const MAX_QUEUE := 3
const SPEECH_MINUTES := 25.0
const DETAIL_INTERVAL := 10.0  # herní minuty mezi obnovami net_detail
## Po urážce od stejné postavy oběť další urážky v tomto okně ignoruje (odejde) – proti griefingu.
const INSULT_IGNORE_MINUTES := 120.0
## Svědci panické ataky / hádky v tomto okruhu (m).
const WITNESS_DIST := 12.0
const CROWD_DIST := 2.5
const CROWD_INTERVAL := 15.0
## Stres z tlačenice za každého člověka navíc (× citlivost postavy na tlačenici).
const CROWD_STRESS := 1.0
## --- vyvážení vztahů (převzato z experimentu FCCS v3/v4, viz docs/relationships.md)
## Hádka ubere ×0,6 nominální ztráty – jinak při ~30 % hádek vztahy nutně padají („studená válka“).
const ARGUE_REL_MULT := 0.6
## Další hovor se stejnou postavou do REPEAT_TALK_WINDOW min má ×0,7 účinku (klesající výnos).
const REPEAT_TALK_WINDOW := 180.0
const REPEAT_TALK_MULT := 0.7
## Výchozí šance na dobrý rozhovor dvou neutrálních lidí v klidu (před povahou, náladou, vztahem).
## Kalibrace (běh 15, 20 seedů × 14 dní): 0,6 dávalo podle drobností v pořadí náhody 37–46 % hádek,
## 0,65 drží průměr uvnitř cílových 20–40 % s rezervou.
const TALK_BASE := 0.65
## Kolik může nálada obou (průměr, −100..100) posunout šanci na dobrý rozhovor (±20 p. b.).
const MOOD_WEIGHT := 0.2
## Stres nad TALK_STRESS_FREE u každého z dvojice ubírá (stres − práh) / TALK_STRESS_DIV.
## (Dřív práh 30 a dělitel 250 – stres z hádek pak sám živil další hádky, viz DEVLOG běh 15.)
const TALK_STRESS_FREE := 35.0
const TALK_STRESS_DIV := 320.0
## Penalizace podle dominantní emoce každého z dvojice: vztek nejvíc, únava a napětí méně
## (unavený nebo nervózní člověk je spíš stručný než útočný).
const TALK_EMOTION_PENALTY := {"nastvany": 0.12, "unaveny": 0.06, "napjaty": 0.06}
## De-eskalace: posluchač s náladou nad DEESCALATE_FROM může hádku utnout smířlivou odpovědí;
## šance roste lineárně do DEESCALATE_MAX při náladě DEESCALATE_FROM + DEESCALATE_SPAN.
const DEESCALATE_FROM := 20.0
const DEESCALATE_SPAN := 30.0
const DEESCALATE_MAX := 0.35
## Stížnost (třenice z domácnosti) jako tón oslovení: o tolik nižší šance na pohodu.
const COMPLAINT_PENALTY := 0.08
## Jak dlouho si postava stížnost „nese“ do příštího oslovení (pak to pustí z hlavy).
const COMPLAINT_TTL := 360.0
## Vyřešená stížnost (pohoda) obrousí křivdu o tolik.
const COMPLAINT_SOFTEN := 3.0
## Stres z hádky a jeho měkký strop: nad (strop − rampa) přibývá čím dál méně (min. ×0,15).
## Strop podle povahy (`argue_stress_cap`, vznětlivý 65: vybuchne a vyfučí, nekumuluje chronický stres).
const ARGUE_STRESS := 10.0
const ARGUE_STRESS_CAP := 85.0
const ARGUE_STRESS_RAMP := 25.0
const ARGUE_STRESS_MIN := 0.15
## Lineární návrat záporného vztahu k nule bez živé křivdy (bodů za den) navíc k exponenciálnímu hojení.
const DRIFT_NEG_PER_DAY := 2.0
## Od jaké hodnoty je vztah „přátelský“ (kamarád a výš) – pro text vzpomínek.
const FRIEND_LEVEL := 25.0
## Úroveň vztahu -> [mužský tvar, ženský tvar, neutrální opis] (sloupec podle gramatického rodu
## DRUHÉ postavy – Grammar.noun_col; neutrální opisy jsou ženského rodu → „moje blízká osoba“).
const REL_LEVELS := [
	[85.0, "nejlepší přítel", "nejlepší přítelkyně", "nejbližší osoba"],
	[60.0, "blízký přítel", "blízká přítelkyně", "blízká osoba"],
	[25.0, "kamarád", "kamarádka", "kamarádská duše"],
	[-24.9, "známý", "známá", "známá osoba"],
	[-60.0, "nepřítel", "nepřítelkyně", "nepřátelská osoba"],
	[-100.0, "úhlavní nepřítel", "úhlavní nepřítelkyně", "úhlavní nepřátelská osoba"],
]

var sim_name := "Postava"
## Gramatický rod postavy ("m"/"f"/"n"/"pl") – volba hráče z CharacterData, nezávislá na těle.
var grammar := "m"
## Zpětná kompatibilita (ženské tvary) – odvozené z rodu, nic jiného.
var female: bool:
	get:
		return grammar == "f"
## Veřejný vzhledový snapshot (CharacterData.public_snapshot) – vykreslení na všech peerech.
var look := {}
## C5-fin: které oblečení postava ve hře právě nosí (OutfitSituation; data postavy se nemění).
const OutfitSituation := preload("res://scripts/sim/outfit_situation.gd")
const IdentitySpeech := preload("res://scripts/character/identity_speech.gd")
const AspirationGoals := preload("res://scripts/sim/aspiration_goals.gd")
var outfit = OutfitSituation.new()
## (a) Tělo podle života (BodyDrift): soukromý stav jen na autoritě; veřejně jen kvantovaný posun net_body.
const BodyDrift := preload("res://scripts/sim/body_drift.gd")
var body_drift = BodyDrift.new()
## Veřejný vizuální posun stavby (promile: x svaly, y tuk; BodyDrift.public_offset). Replikuje se všem.
var net_body := Vector2i.ZERO
## Veřejná kategorie aktivního oblečení (replikuje se všem; klient ji ověří proti schématu).
var net_outfit := ""
## C7c: křestní jméno a přezdívka z CharacterData.identity – first_name() už nedělí sim_name podle mezer
## (víceslovná křestní jména). Přezdívku používají v replikách jen blízcí (IdentitySpeech).
var given_name := ""
var nickname := ""
## C7c: životní aspirace (personality.aspirations; jen autorita) a jejich denní naplňování.
var aspirations: Array = []
var aspiration = AspirationGoals.new()
## (g) Kronika života a deník (LifeChronicle + DiaryWriter): soukromé – jen vlastník přes net_detail; save „chronicle“.
const LifeChronicle := preload("res://scripts/sim/life_chronicle.gd")
const DiaryWriter := preload("res://scripts/sim/diary_writer.gd")
var chronicle = LifeChronicle.new()
var body_color := Color(0.85, 0.55, 0.45)
var trait_ids: Array = [] # legacy/public list for compatibility
var trait_profile: Variant = [] # Array[String] for old characters or weighted Dictionary for sliders
var needs
var mood
var mental
## Individuální citlivosti (hluk, tlačenice, radost, práh těšení) a jejich návyky.
var sensory = SensoryProfile.new()
## Independent vigilance/interpretation; never routed through FCCS.
var vigilance = Vigilance.new()
## Reakce na skutečné či domnělé odmítnutí: soukromý stav, nikoli hratelná SH akce.
var rejection = RejectionResponse.new()
## 19 simultaneous event-driven feelings + private person-directed emotions.
var emotions = EmotionalState.new()
## Stable self-belief (0..1), privately sourced from CharacterData.mind; NOT an emotion meter.
var self_defectiveness_belief := 0.0
## Tracks only edge-triggered audible expression; restored emotional saves need no sound on load.
var _crying_last := false
var _crying_edge_ready := false
## Rozšíření psychiky (neuro profil a další osy, scripts/sim/psyche_ext.gd). Soukromé, vlastní RNG.
var psy = PsycheExt.new()
## Stabilní interní uid postavy (z CharacterData; klíč sociální paměti, nikdy jméno). Soukromé.
var char_uid := ""
## HEXACO osobnost P (−1..1) z PsycheModel – pro drby (poctivost, extraverze). Jen autorita.
var hexaco := {}
## Profil rysů bez osobnostních akcentů (akcenty se přidávají jako váhy acc_* podle režimu obsahu).
var _base_trait_profile: Variant = []
## Private sexuality and consent. Never part of replicated net_detail.
var intimacy = IntimacyState.new()
var _intimacy_resolved := false
var _privacy_mask: Node3D = null
var _seed := 0
## Křivdy a vina (cesta zpět z konfliktu – omluva, usmíření).
var ledger
var rng := RandomNumberGenerator.new()
## Svět – musí mít get_smart_objects() a get_sims().
var world: Node = null
## B3 navigace kolem postavených zdí: trasa aktuální chůze (LotNav cache), nedosažitelné předměty
## (instance_id → do kdy, herní minuty; neukládá se – po načtení se cesta zkusí znovu) a příznak úniku.
var _nav_cache := {}
var nav_blocked := {}
var _nav_escaped := false
## B4b: kdy naposledy postavu kdo zamkl venku (klíč uzlu → herní minuta). Běhový stav, neukládá se.
var _lockout_at := {}
## (a) Zúžené volby: běhový záznam zaseknutí a přípravy (jen autorita; neukládá se – viz ChoiceStrain).
var strain_log = ChoiceStrain.StrainLog.new()
## K1 kariéry: postava je v práci (mimo parcelu). Uzel je skrytý a zaparkovaný daleko pod světem (mimo všechny
## vzdálenostní kontroly – třenice, svědci, soci, zámky), po směně se vrátí na away_return.
const AWAY_POS := Vector3(0.0, -200.0, 0.0)
var away := false
var away_return := Vector3.ZERO
## Proč se akce přerušila ("panic" / "cancel" / "" = jiný důvod) – kariéra podle toho hodnotí odchod z práce.
var _interrupt_reason := ""

var state: int = State.IDLE
var current_action: Dictionary = {}
var target: Node3D = null
var target_point := Vector3.ZERO
var social_partner: Node3D = null
var action_elapsed := 0.0
var walk_elapsed := 0.0
var think_cooldown := 0.0
var last_action_id := ""
var action_counts := {}
var relationships := {}  # jméno postavy -> přátelství (-100 .. 100)
var last_talk := {}      # jméno postavy -> herní minuta posledního rozhovoru
var memories: Array = []  # {"t": herní minuty, "text": String}
var last_tag_time := {}  # tag akce -> herní minuta, kdy ji postava naposledy začala
## Fronta příkazů od hráče: [{"action": Dictionary, "target": Node3D|null}]
var player_queue: Array = []
var speech := ""
var speech_until := -1.0
## true = aktuální plán zadal hráč (nový příkaz ho nepřebije, jen se zařadí za něj).
var by_player := false
## jméno postavy -> herní minuta poslední urážky od ní
var insulted_by := {}
## jméno postavy -> {"topic", "t"}: co mě na ní štve (HouseholdDynamics); vyzní v příštím oslovení.
var pending_complaints := {}
## Kolikrát postava výtku spolkla (statistika pro testy a reporty).
var swallowed_complaints := 0
## Aktivace na začátku rozhovoru (expozice) a jeho výsledek.
var _social_arousal_start := 0.0
var _social_positive := true
var _confide_dismissed := false
var _crowd_timer := 0.0
var _mind_sig := ""
var _helping_me := 0
## Číslo epizody ataky, u které už svědci reagovali (návrat do ataky po dýchání je stejná epizoda).
var _witnessed_episode := -1
## Poslední výsledek copingu (pro testy a UI).
var last_coping_result := {}
## Poslední prožitek dokončené akce {id, experienced, anticipated, surprise} a výsledek omluvy (testy).
var last_experience := {}
var last_apology := {}
## Poslední pokus „vyříkat si to“ (testy, HUD): {target, outcome, p}.
var last_clear_air := {}
## Poslední pozvání / rozchod (testy, HUD): {action, target, outcome, p | hurt…}.
var last_romance := {}
## Poslední flirt / tajná schůzka / konfrontace kvůli nevěře / zrada (testy, ladění; jen autorita).
var last_infidelity := {}
## Poslední pomluva / usmíření (Rivalry) – pro testy a ladění.
var last_rivalry := {}
## Skupina pro romantickou přitažlivost z genderové identity (Romance.GROUP_OF); "" = neuvedeno.
var romance_group := ""

# --- replikovaný stav (čte MultiplayerSynchronizer; na klientu ho zapisuje do SimPuppet)
var net_pos: Vector3:
	get:
		return position
var net_rot: float:
	get:
		return rotation.y
var net_label := ""
var net_emotion := "spokojeny"
var net_mood := 0
var net_posture := "stand"
var net_needs := PackedByteArray()
## "id_akce|index_objektu" během provádění akce (pro zvuky na klientech), jinak "".
var net_action := ""
var net_speech := ""
var net_detail := {}

var visual: Node3D
var _clock
var _detail_timer := 0.0
var _detail_dirty := true


## p_grammar: "m"/"f"/"n"/"pl" (starší volající můžou poslat bool = ženský rod).
func setup(p_name: String, p_grammar: Variant, p_traits: Array, p_color: Color, p_seed: int, p_world: Node) -> void:
	sim_name = p_name
	grammar = Grammar.norm(p_grammar) if typeof(p_grammar) == TYPE_STRING else ("f" if bool(p_grammar) else "m")
	trait_ids = p_traits
	trait_profile = p_traits
	_base_trait_profile = p_traits
	body_color = p_color
	world = p_world
	rng.seed = p_seed
	_seed = p_seed
	needs = Needs.new(rng)
	mood = Mood.new()
	mental = MentalState.new(rng, grammar)
	emotions = EmotionalState.new()
	intimacy = IntimacyState.new()
	_intimacy_resolved = false
	mental.trait_vuln = Traits.sum_param(trait_profile, "vulnerability")
	mental.trait_dep = Traits.sum_param(trait_profile, "dep_vuln")
	mental.sensitivity = mental.baseline_sensitivity()
	ledger = RelLedger.new()
	Traits.apply_decay(trait_profile, needs)
	sensory.setup(trait_profile, {}, p_seed)
	vigilance.configure({}, true)
	rejection.configure({}, true)
	psy = PsycheExt.new()
	psy.configure({}, {}, p_seed, false)
	name = node_name_for(p_name)


## Predispozice k duševním potížím: {"anxiety": 0.6}. Neznámé diagnózy ignoruje.
func set_conditions(conds: Dictionary, initialize_sensitivity: bool = true) -> void:
	mental.conditions = {}
	for id in conds:
		if MentalState.CONDITIONS.has(String(id)) and (typeof(conds[id]) == TYPE_FLOAT or typeof(conds[id]) == TYPE_INT):
			mental.conditions[String(id)] = clampf(float(conds[id]), 0.0, 1.0)
	# Spawn initializes adaptation; live editor changes preserve learned state.
	if initialize_sensitivity:
		mental.sensitivity = mental.baseline_sensitivity(mental_cfg())
	sensory.setup(trait_profile, mental.conditions, _seed)


## Soukromá část CharacterData (jen server/offline): predispozice a vzorce z `mind`.
func apply_character_private(cd: Dictionary, initialize_sensitivity: bool = true) -> void:
	var pers = cd.get("personality", {})
	_apply_identity_names(cd.get("identity", {}))
	if typeof(pers) == TYPE_DICTIONARY:
		aspirations = AspirationGoals.sanitize(pers.get("aspirations", []))
		var levels = pers.get("trait_levels", {})
		if typeof(levels) == TYPE_DICTIONARY and not levels.is_empty():
			trait_profile = levels.duplicate()
			# Keep readable legacy HUD labels; simulation uses the exact levels.
			trait_ids = []
			for id in levels:
				if float(levels[id]) >= 0.5:
					trait_ids.append(String(id))
			trait_ids.sort()
		else:
			# Clearing explicit sliders restores the legacy profile, not stale weights.
			trait_ids = (pers.get("traits", []) as Array).duplicate()
			trait_profile = trait_ids.duplicate()
		mental.trait_vuln = Traits.sum_param(trait_profile, "vulnerability")
		mental.trait_dep = Traits.sum_param(trait_profile, "dep_vuln")
		for k in needs.decay_mult:
			needs.decay_mult[k] = 1.0
		Traits.apply_decay(trait_profile, needs)
	var m = cd.get("mind", {})
	if typeof(m) != TYPE_DICTIONARY:
		return
	self_defectiveness_belief = clampf(float(m.get("self_defectiveness", 0.0)), 0.0, 1.0)
	var p = m.get("predispositions", {})
	set_conditions(p if typeof(p) == TYPE_DICTIONARY else {}, initialize_sensitivity)
	set_patterns({"morning_worse": bool(m.get("morning_worse", false))})
	# 1. osa psychiky (běh 20): individualita a explicitní osobnost jako háčky MentalState – pro všechny tři
	# režimy obsahu, MentalState si vybere podle aktuálního nastavení (přepnutí za běhu funguje hned).
	mental.set_psyche(PsycheModel.hooks_by_mode(cd))
	var psyche_r: Dictionary = PsycheModel.compute(cd)
	var dispositions: Dictionary = psyche_r.get("D", {})
	hexaco = (psyche_r.get("P", {}) as Dictionary).duplicate() if typeof(psyche_r.get("P")) == TYPE_DICTIONARY else {}
	vigilance.configure(dispositions, initialize_sensitivity)
	rejection.configure(dispositions, initialize_sensitivity)
	emotions.configure(dispositions)
	# CharacterData's sexual attraction is independent from romantic attraction.
	# Neither gender identity nor asexuality is inferred from anatomy or libido.
	var identity: Dictionary = cd.get("identity", {})
	var body: Dictionary = cd.get("body", {})
	intimacy.configure({"age": body.get("age", 30),
		"asexual": identity.get("asexual", false),
		"aromantic": identity.get("aromantic", false),
		"sexual_attraction": identity.get("sexual_attracted_to", []),
		"romantic_attraction": identity.get("attracted_to", []),
		"libido": identity.get("libido", 0.5),
		"drive_dysregulation": identity.get("drive_dysregulation", 0.0)})
	romance_group = Romance.group_of(String(identity.get("gender_identity", "")))
	sensory.configure(dispositions)
	char_uid = String(cd.get("uid", "")) if typeof(cd.get("uid", "")) == TYPE_STRING else ""
	# Živá úprava v editoru (initialize_sensitivity = false) zachová naučený stav rozšíření psychiky.
	_base_trait_profile = trait_profile
	psy.configure(m, dispositions, _seed, not initialize_sensitivity)
	psy.configure_worldview(pers if typeof(pers) == TYPE_DICTIONARY else {}, not initialize_sensitivity)
	sensory.channel_gain = psy.neuro.channel_gains(psy.k())
	_apply_accents()


## Individuální vzorce průběhu (ne univerzální příznaky): {"morning_worse": true}.
func set_patterns(p: Dictionary) -> void:
	mental.dep.morning_pattern = bool(p.get("morning_worse", false))


static func node_name_for(p_name: String) -> String:
	return p_name.validate_node_name().replace(" ", "_")


func _ready() -> void:
	_clock = get_node("/root/GameClock")
	visual = SimVisual.new()
	visual.configure(body_color, female)
	_outfit_init()
	_body_apply()
	if given_name == "" and typeof(look.get("identity")) == TYPE_DICTIONARY:
		_apply_identity_names(look["identity"])
	if not look.is_empty():
		visual.apply_look(look)
	add_child(visual)
	_clock.time_advanced.connect(sim_tick)
	_clock.day_changed.connect(_on_day_changed)
	var gs_bd := get_node_or_null("/root/GameSettings")
	if gs_bd != null and gs_bd.has_signal("changed"):
		gs_bd.changed.connect(_on_body_setting_changed)
	think_cooldown = rng.randf_range(0.0, 3.0)
	for c in Traits.cravings(trait_profile):
		last_tag_time[c[0]] = _clock.total_minutes - rng.randf_range(0.0, float(c[1]) * 42.0)
	mood.evaluate(needs, trait_profile, _extra_moodlets())
	_update_net(0.0)
	_update_visual()


func _on_day_changed(_day: int) -> void:
	mental.new_day()
	_body_day()
	_aspiration_day(_day)
	var closed: Array = chronicle.new_day(_day)
	# (g) Ozvěna kapitol: uzavřená kapitola se vrací ve světě (jizvy, rozhovory, pověst) – jen autorita.
	if not closed.is_empty() and world != null and world.has_method("echo_chapters_closed"):
		world.echo_chapters_closed(self, closed)
	_detail_dirty = true


## Česká slovesa podle gramatického rodu: „Uvařil(a)“ -> „Uvařil“ / „Uvařila“ / „Uvařilo“ / „Uvařili“.
func gendered(text: String) -> String:
	return Grammar.form(text, grammar)


func first_name() -> String:
	return given_name if given_name != "" else sim_name.split(" ")[0]


func display_action() -> String:
	if state == State.IDLE:
		return "Přemýšlí, co dál…"
	var label: String = current_action.get("label", "?")
	if state == State.WALKING:
		return "Jde: " + label.to_lower()
	return label


func get_mood_value() -> float:
	return mood.value


func get_emotion() -> String:
	return mood.emotion


## other_g: gramatický rod druhé postavy ("m"/"f"/"n"/"pl"; bool = ženský rod – zpětná kompatibilita).
static func relationship_label(value: float, other_g: Variant) -> String:
	var g: String = Grammar.norm(other_g) if typeof(other_g) == TYPE_STRING else ("f" if bool(other_g) else "m")
	var col := 1 + Grammar.noun_col(g)
	for lvl in REL_LEVELS:
		if value >= lvl[0]:
			return lvl[col]
	return REL_LEVELS[-1][col]


# ---------------------------------------------------------------- simulace

func sim_tick(dm: float) -> void:
	var suppress: Dictionary = {}
	if state == State.ACTING:
		suppress = current_action.get("suppress", {})
	# Cirkadiánní únava: v noci vzhůru energie ubývá rychleji.
	if _clock.is_night() and not (state == State.ACTING and current_action.get("tags", []).has("sleep")):
		suppress = suppress.duplicate()
		suppress["energy"] = float(suppress.get("energy", 1.0)) * 1.6
	# Napětí vyčerpává.
	suppress = suppress.duplicate()
	suppress["energy"] = float(suppress.get("energy", 1.0)) * mental.energy_drain_mult()
	if not psy.mood.is_empty():
		suppress["energy"] = float(suppress["energy"]) * psy.mood.energy_mult(psy.k())
	if not psy.voice.loops.is_empty():
		suppress["energy"] = float(suppress["energy"]) * psy.voice.energy_drain_mult()
	if psy.eating.food_anxiety > 0.0:
		suppress["energy"] = float(suppress["energy"]) * psy.eating.energy_mult()
	# (a) Kondice z dlouhodobého pohybu: menší únava (BodyDrift; vypnuto = beze změny).
	if body_drift.fitness > 0.0 and body_change_enabled():
		suppress["energy"] = float(suppress["energy"]) * body_drift.energy_mult()
	body_drift.note_minute(dm, float(mental.stress), _is_sleeping())
	needs.tick(dm, suppress)
	mood.tick(dm)
	sensory.tick(dm)
	_check_cravings()
	_mental_tick(dm)
	_psyche_tick(dm)
	ledger.decay(dm, Traits.mult_param(trait_profile, "grudge_tau"), Traits.mult_param(trait_profile, "guilt_tau"))
	_heal_relationships(dm)
	mood.evaluate(needs, trait_profile, _extra_moodlets())
	# Interpret current context; emotion values never automatically change stress.
	emotions.tick(dm, {"social": needs.values["social"], "stress": mental.stress,
		"burden": mental.dep.burden, "threat": mental.threat,
		"regulation": mental.regulation(float(needs.values["energy"]), float(needs.values["hunger"])),
		"support": mental.support, "sleeping": _is_sleeping(),
		"social_drive": Traits.weight(trait_profile, "spolecensky")})
	if not _crying_edge_ready:
		_crying_last = emotions.crying
		_crying_edge_ready = true
	elif _crying_last != emotions.crying:
		_crying_last = emotions.crying
		crying_changed.emit(self, _crying_last)
		if _crying_last:
			_chronicle_note(gendered("Brečel(a) jsem."), {"kind": "cried"})
	intimacy.tick(dm, {"safety": emotions.level("safety") / 100.0,
		"stress": mental.stress, "energy": needs.values["energy"], "now": now()})
	if speech != "" and _clock.total_minutes > speech_until:
		speech = ""
	match state:
		State.IDLE:
			think_cooldown -= dm
			if not player_queue.is_empty():
				_run_queued()
			elif think_cooldown <= 0.0:
				_decide()
		State.WALKING:
			_walk(dm)
		State.ACTING:
			_act(dm)
	_update_net(dm)
	_update_visual()


## Aktuální herní čas v minutách.
## Kolik radosti postava právě dokáže prožít (anhedonie z deprese + stres + vlastní citlivost).
func joy_capacity() -> float:
	return sensory.joy_capacity(mental.dep.hedonic, mental.stress) * mental.dep.joy_severity_mult()


## Příjemný moodlet: síla podle toho, kolik radosti postava právě unese (ne každého potěší stejně).
func add_joy_moodlet(id: String, label: String, emo: String, strength: float, duration: float) -> void:
	var k := joy_capacity() if strength > 0.0 else 1.0
	if strength > 0.0 and strength * k < 1.0:
		return  # tak slabé, že to postava ani nevnímá
	var had_moodlet: bool = mood.has_moodlet(id)
	var delivered: float = strength * k
	mood.add_moodlet(id, label, emo, delivered, duration)
	# A new positive event can raise real arousal; refreshing the same moodlet
	# does not farm excitement. Calm contentment need not mean high arousal.
	if mental != null and not had_moodlet and delivered > 0.0 and emo in ["stastny", "energicky", "soustredeny"]:
		var gain := 2.5 if emo == "energicky" else (1.5 if emo == "stastny" else 0.8)
		mental.on_positive_stimulus(delivered * gain)


func now() -> float:
	return _clock.total_minutes


## Čas hojí: záporný vztah bez živé křivdy se pomalu vrací k neutrálu (exponenciálně ~10 dní
## + lineárně DRIFT_NEG_PER_DAY). Dokud křivda trvá, nic se nehojí – proto má smysl ji uzavřít
## omluvou. Kladné vztahy se tu nemění (vyprchání bez kontaktu řeší HouseholdDynamics).
func _heal_relationships(dm: float) -> void:
	var k := 1.0 - exp(-dm / 14400.0)
	var lin := DRIFT_NEG_PER_DAY * dm / 1440.0
	for n in relationships:
		var r: float = float(relationships[n])
		if r < 0.0 and ledger.grudge(String(n)) < 5.0:
			relationships[n] = minf(r - r * k + lin, 0.0)


## Moodlety z jiných systémů: duševní stav + nejsilnější výčitky a křivda (přepočítávají se každý krok).
func _extra_moodlets() -> Array:
	var out: Array = mental.mood_entries()
	if psy != null and not psy.is_neutral() and _clock != null:
		out.append_array(psy.neuro.mood_entries(now(), psy.k()))
		out.append_array(psy.mood.mood_entries(psy.k(), mental.stress))
	if psy != null and not psy.voice.loops.is_empty():
		out.append_array(psy.voice.mood_entries(psy.k()))
	if psy != null and not psy.accents.is_empty():
		out.append_array(psy.accents.mood_entries(float(needs.values["social"])))
	if psy != null and not psy.ocd.is_empty() and _clock != null:
		out.append_array(psy.ocd.mood_entries(psy.k(), now()))
	if psy != null and psy.eating.active():
		out.append_array(psy.eating.mood_entries())
	if psy != null and psy.psychosis.activity > 0.0:
		out.append_array(psy.psychosis.mood_entries(psy.k()))
	if psy != null and not psy.subs.is_empty() and _clock != null:
		out.append_array(psy.subs.mood_entries(now(), psy.sub_withdrawal, psy.sub_withdrawal_id, _subs_k()))
	if psy != null and not psy.betrayal.is_empty() and _clock != null:
		out.append_array(psy.betrayal.mood_entries(psy.k(), now()))
	if psy != null and psy.trauma.has_imprints() and _clock != null:
		out.append_array(psy.trauma.mood_entries(psy.k(), now()))
	if psy != null and not psy.socdep.is_neutral():
		out.append_array(psy.socdep.mood_entries(psy.k(), grammar))
	var gname := ""
	var gmax := 0.0
	for n in ledger.guilt:
		if float(ledger.guilt[n]) > gmax:
			gmax = float(ledger.guilt[n])
			gname = String(n)
	if gmax > 25.0:
		out.append({"id": "vycitky", "label": "Výčitky: " + gname.split(" ")[0], "emotion": "smutny",
			"strength": -lerpf(4.0, 12.0, clampf((gmax - 25.0) / 75.0, 0.0, 1.0)), "remaining": -1.0})
	var rname := ""
	var rmax := 0.0
	for n in ledger.grudges:
		if float(ledger.grudges[n]) > rmax:
			rmax = float(ledger.grudges[n])
			rname = String(n)
	if rmax > 30.0:
		out.append({"id": "krivda", "label": "Křivda: " + rname.split(" ")[0], "emotion": "nastvany",
			"strength": -lerpf(3.0, 10.0, clampf((rmax - 30.0) / 70.0, 0.0, 1.0)), "remaining": -1.0})
	return out


## Nastavení obsahu pro simulaci (na serveru platí nastavení serveru).
func mental_cfg() -> Dictionary:
	var gs := get_node_or_null("/root/GameSettings") if is_inside_tree() else null
	if gs == null:
		return {"conditions": true, "episodes": true, "thought_rate": 1.0}
	return {"conditions": gs.allows_conditions(), "episodes": gs.allows_episodes(), "thought_rate": gs.thought_rate()}


func content_allowed(tag: String) -> bool:
	if tag == "":
		return true
	var gs := get_node_or_null("/root/GameSettings") if is_inside_tree() else null
	return gs == null or gs.allows_content(tag)


func _is_sleeping() -> bool:
	return state == State.ACTING and current_action.get("tags", []).has("sleep")


func _in_panic_action() -> bool:
	return state == State.ACTING and bool(current_action.get("involuntary", false))


## Postava právě dělá něco, co během ataky pomáhá (dýchání, cesta za někým, komu se svěří).
func _grounding_now() -> bool:
	return state != State.IDLE and bool(current_action.get("usable_in_panic", false))


func _mental_tick(dm: float) -> void:
	var cfg := mental_cfg()
	var was_panic: bool = mental.panic_active
	var ctx := {"energy": needs.values["energy"], "hunger": needs.values["hunger"], "needs": needs.values,
		"sleeping": _is_sleeping(), "night": _clock.is_night(), "now": now(), "cfg": cfg, "hour": _clock.get_hour(),
		"grounding": _grounding_now() or _helping_me > 0}
	mental.tick(dm, ctx)
	if mental.panic_active and not was_panic:
		emotions.impulse("panic_start")
	elif was_panic and not mental.panic_active:
		emotions.impulse("panic_end")
	vigilance.tick(dm, _is_sleeping(), mental.support > 0.2)
	rejection.tick(dm, _is_sleeping(), mental.support, mental.stress,
		mental.regulation(float(needs.values["energy"]), float(needs.values["hunger"])), _allows_rejection_risk())
	# Tlačenice: kolik lidí je těsně kolem (sociální úzkost, samotáři).
	_crowd_timer -= dm
	# Spící tlačenici nevnímá (běh 23, matice 8 postav: spaní na zemi vedle ostatních přidávalo úzkostné postavě
	# přes noc desítky bodů stresu „z davu“). Rušení ve spánku řeší hluk (HouseholdDynamics), ne dav.
	var crowd_check := _crowd_timer <= 0.0 and world != null
	if crowd_check:
		_crowd_timer = CROWD_INTERVAL
	if crowd_check and not _is_sleeping():
		var near := 0.0
		var cnt := 0
		for o in world.get_sims():
			if o != self and o.global_position.distance_to(global_position) < CROWD_DIST:
				cnt += 1
				# Blízcy lidé nejsou „dav“ – oblíbený člověk vedle vadí jen napůl.
				near += 0.5 if float(relationships.get(o.sim_name, 0.0)) > 30.0 else 1.0
		if cnt >= 2:
			# Tlačenice nevyčerpává každého stejně (samotář vs. společenský) a člověk si zvyká.
			var amt := CROWD_STRESS * maxf(near - 1.0, 0.0) * sensory.crowd_factor()
			sensory.expose_crowd(CROWD_INTERVAL)
			on_sensory_exposure("crowd", maxf(near - 1.0, 0.0))
			if amt > 0.2:
				mental.on_stressor("crowd", amt, cfg)
	if mental.panic_active and not _in_panic_action() and not _grounding_now():
		_enter_panic()
	elif not mental.panic_active and was_panic:
		panic_changed.emit(self, false)
	if not mental.panic_active:
		_helping_me = 0  # samoléčení: bez ataky nikdo „nepomáhá“ (pojistka proti visícímu počítadlu)
	var sig := "%s|%d|%s" % [mental.state_label(), mental.thoughts.size(),
		mental.thoughts[-1]["text"] if not mental.thoughts.is_empty() else ""]
	if sig != _mind_sig:
		_mind_sig = sig
		_detail_dirty = true


## Panická ataka – mimovolný symptom. Přeruší, co postava dělá (hráčův rozdělaný příkaz
## vrátí na začátek fronty), hráč ale není zamčený: dýchání nebo svěření jde zadat i teď.
func _enter_panic() -> void:
	if not content_allowed("mental_health"):
		mental.end_panic()
		return
	var resume: Dictionary = {}
	if by_player and not current_action.is_empty() and not bool(current_action.get("involuntary", false)) \
			and not bool(current_action.get("system", false)) and String(current_action.get("object", "")) != "sim" \
			and not bool(current_action.get("away", false)):
		resume = {"action": ActionLibrary.get_action(String(current_action.get("id", ""))), "target": target}
	if state == State.ACTING:
		_interrupt_reason = "panic"
		_finish(true)
	elif state == State.WALKING:
		_abort()
	if not resume.is_empty() and not resume["action"].is_empty():
		player_queue.push_front(resume)
		while player_queue.size() > MAX_QUEUE:
			player_queue.pop_back()
	by_player = false
	current_action = ActionLibrary.get_action("panic").duplicate(true)
	target = null
	say(ActionLibrary.random_line("panic", rng))
	_begin_acting()
	# Návrat do ataky po dýchání je pořád stejná epizoda – svědci reagují jen jednou.
	if _witnessed_episode != mental.panic_count:
		_witnessed_episode = mental.panic_count
		remember("Panická ataka. Myslel(a) jsem, že umřu.")
		panic_changed.emit(self, true)
		_alert_witnesses()


## Svědci ataky reagují podle vztahu, povahy a vlastního stavu: pomoc, nebo stigma.
func _alert_witnesses() -> void:
	if world == null:
		return
	var cfg := mental_cfg()
	var helper_found := false
	for o in world.get_sims():
		if o == self or not o.has_method("command") or o.global_position.distance_to(global_position) > WITNESS_DIST:
			continue
		if o.by_player and o.state != State.IDLE:
			continue  # hráčova postava reaguje jen na hráčův příkaz
		if o._is_sleeping() or o.mental.panic_active:
			continue
		var rel: float = float(o.relationships.get(sim_name, 0.0))
		# Svědek ataky o ní může mluvit (jen v plném režimu duševního zdraví – hlídá GossipNetwork).
		if world.has_method("gossip_observe"):
			world.gossip_observe(o, self, "panic")
		var stigma_p := clampf(0.08 + Traits.sum_param(o.trait_profile, "stigma") - rel / 150.0 + o.mental.stress / 300.0, 0.02, 0.8)
		var help_p := clampf(0.35 + rel / 100.0 - Traits.sum_param(o.trait_profile, "stigma"), 0.0, 0.9)
		if o.mental.arousal > 60.0:
			help_p *= 0.5  # kdo je sám v úzkosti, má málo sil pomáhat
		if rng.randf() < stigma_p:
			o.say(ActionLibrary.random_line("stigma", o.rng))
			mental.on_stressor("stigma", 10.0, cfg)
			mood.add_moodlet("stigma_" + String(o.name), "Zahanbení: " + o.first_name(), "smutny", -12.0, 480.0)
			relationships[o.sim_name] = clampf(float(relationships.get(o.sim_name, 0.0)) - 4.0, -100.0, 100.0)
			mental.add_thought("stigma", now(), {}, cfg)
			mental.dep.on_event(0.015, cfg)
			ledger.on_hurt_by(o.sim_name, 10.0, now())
			o.ledger.on_hurt_other(sim_name, 3.0)  # často si ani neuvědomí, jak moc ublížil/a
			remember_social(o, "humiliation", 0.6, "self", interpret_intent(0.3))
			inner_trigger("failure", o, 0.35)
			remember("%s mi řekl%s, ať nedělám scény" % [o.sim_name, Grammar.past(o.grammar)])
		elif not helper_found and rng.randf() < help_p and o.state != State.WALKING:
			if o.state == State.ACTING:
				if not bool(o.current_action.get("interruptible", true)) or o.social_partner != null:
					continue
				o._finish(true)
			o.by_player = false
			o.start_plan(ActionLibrary.get_action("comfort_panic"), self)
			helper_found = true
	_detail_dirty = true


## Přijme někoho, kdo jde pomoct (jen během ataky).
func accepts_support() -> bool:
	return mental.panic_active or _in_panic_action()


func receive_support_from(helper: Node3D) -> void:
	var rel: float = float(helper.relationships.get(sim_name, 0.0))
	mental.receive_support(rel, Traits.mult_param(trait_profile, "support_accept"), now())
	add_joy_moodlet("pomoc_" + String(helper.name), "Někdo při mně stál", "spokojeny", 8.0, 600.0)
	socdep_contact("support", helper)
	ledger.record_trust(helper.sim_name, "support", 9.0)
	remember_social(helper, "support", 0.8)
	# Kdo zažil pomoc, rád to o pomocníkovi řekne dál (pozitivní drb).
	if world != null and world.has_method("gossip_observe"):
		world.gossip_observe(self, helper, "kind")
	inner_positive("warm", helper)
	psy.worldview.experience("community", 0.02)
	psy.worldview.experience("optimism", 0.02)
	emotions.impulse("helped", helper.sim_name)
	helper.emotions.impulse("comforted_other", sim_name)
	remember("%s mi pomohl%s při panické atace" % [helper.sim_name, Grammar.past(helper.grammar)])
	for pair in [[self, helper], [helper, self]]:
		var a: Node3D = pair[0]
		var b: Node3D = pair[1]
		var c0: float = float(a.relationships.get(b.sim_name, 0.0))
		a.relationships[b.sim_name] = clampf(c0 + 4.0, -100.0, 100.0)
		a.note_relationship_change(b, c0, float(a.relationships[b.sim_name]))
		a._detail_dirty = true
	_learn_connection(helper)
	helper.say(ActionLibrary.random_line("support", helper.rng, true), self)


## Bude partner naslouchat, nebo odbyde? (pro svěření se)
func dismisses_confide(asker: Node3D) -> bool:
	var rel: float = float(relationships.get(asker.sim_name, 0.0))
	var p := clampf(0.12 + Traits.sum_param(trait_profile, "stigma") - rel / 120.0 + mental.stress / 250.0, 0.03, 0.85)
	if mood.emotion == "nastvany":
		p += 0.15
	return rng.randf() < p


func _decide() -> void:
	# K1: do práce posílá postavu rozvrh oboru (Career.ai_choice), ne planner (pracovní akce jsou player_only).
	if world != null and world.has_method("career_ai_choice"):
		var cid: String = world.career_ai_choice(self)
		if cid != "":
			var ca: Dictionary = ActionLibrary.get_action(cid)
			if not ca.is_empty():
				by_player = false
				start_plan(ca, null)
				return
	# (a) Terapie: sezení podle termínu (jít / vynechat), jinak nejvýš jedno rozhodnutí denně (TherapyHooks.ai_choice).
	if world != null and world.has_method("therapy_ai_choice"):
		var tid: String = world.therapy_ai_choice(self)
		if tid != "":
			var ta: Dictionary = ActionLibrary.get_action(tid)
			if not ta.is_empty():
				by_player = false
				start_plan(ta, null)
				return
	# (c) Coming out: nejvýš jednou za 3 dny zvážit, jestli to říct blízkému doma (DisclosureHooks.ai_choice).
	if world != null and world.has_method("disclosure_ai_choice"):
		var dtg = world.disclosure_ai_choice(self)
		if dtg != null and is_instance_valid(dtg):
			var da: Dictionary = ActionLibrary.get_action("come_out")
			if not da.is_empty():
				by_player = false
				start_plan(da, dtg)
				return
	# (g) Ozvěna kapitol: nejvýš jednou denně – otevřít se blízkému o vlastní jizvě, nebo nabídnout rozhovor
	# blízkému s jizvou (ChapterEchoHooks.ai_choice).
	if world != null and world.has_method("echo_ai_choice"):
		var ech: Dictionary = world.echo_ai_choice(self)
		if not ech.is_empty() and ech.get("target") != null and is_instance_valid(ech["target"]):
			var ea: Dictionary = ActionLibrary.get_action(String(ech["id"]))
			if not ea.is_empty():
				by_player = false
				start_plan(ea, ech["target"])
				return
	# (c) Tajemství z čekárny: velmi nepoctivá postava se silným sokem, kterého potkala na poliklinice – nejvýš jednou
	# denně a vzácně (ClinicSecretHooks.ai_choice; odstrašuje vlastní strach ze stigmatu a pomstychtivost oběti).
	if world != null and world.has_method("clinic_secret_ai_choice"):
		var csc: Dictionary = world.clinic_secret_ai_choice(self)
		if not csc.is_empty() and csc.get("target") != null and is_instance_valid(csc["target"]):
			var csa: Dictionary = ActionLibrary.get_action(String(csc["id"]))
			if not csa.is_empty():
				by_player = false
				start_plan(csa, csc["target"])
				return
	# (g) Hazard: přiznání prosázených peněz / sebevyloučení – nejvýš jednou denně (GamblingHooks.ai_choice).
	if world != null and world.has_method("gambling_ai_choice"):
		var gid: String = world.gambling_ai_choice(self)
		if gid != "":
			var ga: Dictionary = ActionLibrary.get_action(gid)
			if not ga.is_empty():
				by_player = false
				start_plan(ga, null)
				return
	# K2 Šedá ekonomika: kšeft pod finančním tlakem / přiznání / slib skončit – jedna kostka denně (HustleHooks.ai_choice).
	if world != null and world.has_method("hustle_ai_choice"):
		var hid: String = world.hustle_ai_choice(self)
		if hid != "":
			var ha: Dictionary = ActionLibrary.get_action(hid)
			if not ha.is_empty():
				by_player = false
				start_plan(ha, null)
				return
	# (b) Hospoda U Viaduktu: večer, nejvýš jedno rozhodnutí denně (PubHooks.ai_choice; kdo omezuje, jde na nealko).
	if world != null and world.has_method("pub_ai_choice"):
		var pid: String = world.pub_ai_choice(self)
		if pid != "":
			var pa: Dictionary = ActionLibrary.get_action(pid)
			if not pa.is_empty():
				by_player = false
				start_plan(pa, null)
				return
	# (g) Peníze: půjčka, podpora, splátky, přiznání dluhu – nejvýš jedno rozhodnutí denně (BillsHooks.ai_choice).
	if world != null and world.has_method("bills_ai_choice"):
		var mid: String = world.bills_ai_choice(self)
		if mid != "":
			var ma: Dictionary = ActionLibrary.get_action(mid)
			if not ma.is_empty():
				by_player = false
				start_plan(ma, null)
				return
	var choice: Dictionary = Planner.choose(self, _reachable_objects(world.get_smart_objects()), world.get_sims(), rng, _clock.get_hour())
	if choice.is_empty():
		think_cooldown = 5.0
		return
	by_player = false
	start_plan(choice["action"], choice["target"])


func start_plan(action: Dictionary, tgt: Node3D) -> void:
	if String(action.get("id", "")) == "compulsion" and not psy.ocd.is_empty():
		action = action.duplicate(true)
		action["label"] = psy.ocd.COMPULSION_LABEL.get(psy.ocd.theme, action["label"])
	# Hyperfokus / časová slepota / pracovní paměť natáhnou jen AUTONOMNÍ akci (hráčův příkaz se nemění).
	if not by_player and not psy.is_neutral():
		var dmul: float = psy.neuro.duration_mult(action, false, psy.k())
		if dmul > 1.0 + 1e-6:
			action = action.duplicate(true)
			action["duration"] = float(action.get("duration", 30.0)) * dmul
			action["psy_extended"] = true
	current_action = action
	target = tgt
	walk_elapsed = 0.0
	_nav_cache.clear()
	_nav_escaped = false
	# Zpráva na dálku (tell_victim_text): k adresátovi se nechodí – může být v práci, v hospodě nebo spát.
	if bool(action.get("remote", false)) and tgt != null and is_instance_valid(tgt) and _is_sim(tgt):
		target = null
		_start_clinic_text(tgt, action.duplicate(true))
		return
	# K1: do práce se odchází po chodníku k ulici (zamčené dveře / zdi to můžou znemožnit – pak se nejde).
	if bool(action.get("away", false)) and tgt == null and world != null and world.has_method("work_exit"):
		var ex = world.work_exit()
		if ex != null and is_instance_valid(ex):
			target = ex
			target_point = ex.global_position
			state = State.WALKING
			return
	if tgt == null:
		_begin_acting()
		return
	if tgt.has_method("reserve"):
		if not tgt.reserve(self):
			_abort()
			return
		target_point = tgt.get_use_position(self)
	state = State.WALKING


# ---------------------------------------------------------------- příkazy hráče

## Příkaz od hráče (už zvalidovaný NetSession). action["id"] == "cancel" zruší frontu
## i probíhající akci. Ostatní akce se zařadí do fronty; přeruší přerušitelnou akci.
## Vrací false, když je fronta plná.
## Postava odchází ze světa (hráč s vlastní postavou se odpojil): ukončí akci, uvolní objekt
## a rozhovor, aby po ní nezůstaly rezervace ani „visící“ partner.
func leave_world() -> void:
	player_queue.clear()
	if state == State.ACTING:
		_finish(true)
	elif state == State.WALKING:
		_abort()
	_leave_target()
	target = null
	if _clock != null and _clock.time_advanced.is_connected(sim_tick):
		_clock.time_advanced.disconnect(sim_tick)
		_clock.day_changed.disconnect(_on_day_changed)


## K1: odchod z parcely do práce / návrat (viz AWAY_POS).
func _go_away() -> void:
	away_return = global_position
	away = true
	target = null
	global_position = AWAY_POS
	visible = false


func _come_back() -> void:
	away = false
	# Domů se přichází po chodníku (nestavitelný koridor): během směny mohl někdo na původním místě postavit
	# zeď nebo zamknout místnost – postava ji při odchodu nehlídala (audit Gemini 24. 11. #5).
	var ex = world.work_exit() if world != null and is_instance_valid(world) and world.has_method("work_exit") else null
	global_position = ex.global_position if ex != null else away_return
	visible = true


## Obnova ze save (GameSave): postava uložená během směny zůstane v práci; vadný / chybějící návratový bod
## = chodník u domu. Postava uložená „pod světem“ bez probíhající směny se vrátí na chodník.
func restore_away(is_away: bool, ret: Variant, fallback: Vector3) -> void:
	var ok_ret: bool = typeof(ret) == TYPE_VECTOR3 and is_finite(ret.x) and is_finite(ret.y) and is_finite(ret.z) \
		and absf(ret.x) < 1.0e4 and absf(ret.z) < 1.0e4 and ret.y > -50.0 and ret.y < 100.0
	var shift: bool = state == State.ACTING and bool(current_action.get("away", false))
	if is_away and shift:
		away = true
		away_return = ret if ok_ret else fallback
		global_position = AWAY_POS
		visible = false
		return
	away = false
	visible = true
	if is_away or global_position.y < -50.0:
		global_position = ret if ok_ret else fallback


func command(action: Dictionary, tgt: Node3D) -> bool:
	if action.get("id", "") == "cancel":
		player_queue.clear()
		if _in_panic_action():
			return true  # symptom se zrušit nedá – fronta se vyprázdní, ataka doběhne
		if state == State.ACTING:
			if current_action.get("tags", []).has("sleep"):
				mood.add_moodlet("rozespaly", "Rozespalý – někdo ho vzbudil", "unaveny", -8.0, 120.0)
			_interrupt_reason = "cancel"
			_finish(true)
		elif state == State.WALKING:
			_abort()
		think_cooldown = 3.0
		return true
	# Během panické ataky: dýchání / svěření ji přeruší (hráč má vždy možnost jednat –
	# ani plná fronta to nezablokuje), ostatní příkazy počkají, až ataka odezní.
	if _in_panic_action() and bool(action.get("usable_in_panic", false)):
		player_queue.push_front({"action": action, "target": tgt})
		while player_queue.size() > MAX_QUEUE:
			player_queue.pop_back()
		_finish(true)
		_run_queued()
		return true
	if player_queue.size() >= MAX_QUEUE:
		return false
	if _in_panic_action():
		player_queue.append({"action": action, "target": tgt})
		return true
	player_queue.append({"action": action, "target": tgt})
	if state == State.IDLE:
		_run_queued()
	elif not by_player:
		# Vlastní rozhodnutí AI hráč přebije hned; hráčovy příkazy se řadí za sebe.
		if state == State.WALKING:
			_abort()
			_run_queued()
		elif bool(current_action.get("interruptible", true)):
			_finish(true)
			_run_queued()
	return true


func _run_queued() -> void:
	while not player_queue.is_empty():
		var cmd: Dictionary = player_queue.pop_front()
		var tgt = cmd["target"]
		if tgt != null and not is_instance_valid(tgt):
			continue
		if tgt != null and tgt.has_method("is_available") and not tgt.is_available(self):
			mood.add_moodlet("obsazeno", "Obsazeno! Někdo mě předběhl", "nesvuj", -4.0, 60.0)
			_routine_disrupted()
			continue
		if tgt != null and _is_sim(tgt):
			if bool(cmd["action"].get("approach_only", false)):
				if not tgt.accepts_support():
					continue
			elif not bool(cmd["action"].get("remote", false)) and not tgt.can_join_social(self) \
					and not _clear_air_answer_only(cmd["action"], tgt):
				_consent_missed(cmd["action"], tgt)
				continue
		by_player = true
		if _maybe_hesitate(cmd):
			return
		if _maybe_choke(cmd):
			return
		start_plan(cmd["action"], tgt)
		return


## Přijatý návrh jiného hráče (ProposalPolicy) se teď nedá provést – druhá postava spí, mluví s někým nebo plní
## příkaz svého hráče. Oba hráči se to dozví (nic se neztratí potichu); odstup dvojice se nenastavuje.
func _consent_missed(act: Dictionary, tgt: Node) -> void:
	if String(act.get("consent_by", "")) == "" or world == null or not is_instance_valid(world):
		return
	var n = world.get("net")
	if n != null and is_instance_valid(n) and n.has_method("proposal_missed"):
		n.proposal_missed(self, tgt)


## Deprese: bariéra iniciace u hráčova příkazu. Příkaz se nikdy neodmítne – postava se jen
## může chvíli „nemoct dokopat“ (zrušitelné; po váhání příkaz provede). Ne vždy a ne u lehkých akcí.
func _maybe_hesitate(cmd: Dictionary) -> bool:
	if bool(cmd.get("hesitated", false)) or not content_allowed("mental_health"):
		return false
	if not bool(mental_cfg().get("episodes", true)):
		return false
	var b: float = mental.dep.barrier(ActionLibrary.effort(cmd["action"]))
	# Obtížné zahájení (neuro profil): stejná zrušitelná bariéra jako u deprese, jen u povinností.
	if not psy.is_neutral():
		b = maxf(b, psy.neuro.initiation_barrier(cmd["action"], psy.k()))
	if b < 0.3 or rng.randf() > b * 1.4:
		return false
	cmd["hesitated"] = true
	player_queue.push_front(cmd)
	var h: Dictionary = ActionLibrary.get_action("hesitate").duplicate(true)
	h["duration"] = rng.randf_range(4.0, 6.0 + b * 30.0)
	h["label"] = "Nemůže se dokopat: " + String(cmd["action"].get("label", "")).to_lower()
	current_action = h
	target = null
	if rng.randf() < 0.5:
		say(ActionLibrary.random_line("hesitate", rng))
	_begin_acting()
	return true


## (a) Zúžené volby (ChoiceStrain): zátěž vázaná na konkrétního člověka 0..1 – otisk traumatu s ním spojený,
## nebo rána ze zrady (akutní bolest, slaběji jizva). Jen autorita; nic z toho neopouští server.
func strain_person(tgt) -> float:
	if tgt == null or not is_instance_valid(tgt) or tgt == self or not (tgt is Node) or not _is_sim(tgt) or psy == null:
		return 0.0
	var uid := memory_key(tgt)
	if uid == "":
		return 0.0
	var p := 0.0
	for imp in psy.trauma.imprints:
		if String(imp.get("who", "")) == uid:
			var sens := clampf(float(imp.get("sens", 0.0)), 0.0, 1.0)
			var avoid := clampf(float(imp.get("avoid", 0.0)), 0.0, 1.0)
			p = maxf(p, sens * (0.5 + 0.5 * avoid))
	var w: Dictionary = psy.betrayal.find(uid)
	if not w.is_empty() and _clock != null:
		p = maxf(p, clampf(maxf(float(psy.betrayal.felt(w, now())), 0.6 * float(w.get("scar", 0.0))), 0.0, 1.0))
	return p if is_finite(p) else 0.0


## Napětí věty daného druhu vůči `tgt` (null = obecně). 0 při vypnutém duševním zdraví.
func strain_for(kind: String, tgt) -> float:
	if mental == null or psy == null or not content_allowed("mental_health"):
		return 0.0
	var cfg := mental_cfg()
	var cond := bool(cfg.get("conditions", true))
	var ctx := {"arousal": mental.aversive_arousal() / 100.0, "social": mental.social_difficulty(cfg),
		"low": float(mental.dep.burden) if cond else 0.0, "person": strain_person(tgt), "k": psy.k(),
		"steady": _clock != null and strain_log.is_steady(now())}
	return ChoiceStrain.strain(kind, ctx)


## Soukromé stupně pro HUD vlastníka: obecně podle druhu + jen osoby, u kterých se stupeň liší.
## Jen celá čísla 0–3 (žádné hodnoty úzkosti ani jména zkušeností); posílá se jen v net_detail vlastníkovi.
func strain_hud() -> Dictionary:
	if mental == null or psy == null or not content_allowed("mental_health"):
		return {}
	var gen := {}
	for kind in ChoiceStrain.KINDS:
		gen[kind] = ChoiceStrain.tier(strain_for(kind, null))
	var who := {}
	if world != null and is_instance_valid(world) and world.has_method("get_sims"):
		for other in world.get_sims():
			if other == self or not is_instance_valid(other) or strain_person(other) <= 0.0:
				continue
			var row := {}
			var differs := false
			for kind in ChoiceStrain.KINDS:
				row[kind] = ChoiceStrain.tier(strain_for(kind, other))
				differs = differs or int(row[kind]) != int(gen[kind])
			if differs:
				who[String(other.name)] = row
	return {"k": gen, "who": who}


## (a) Zúžené volby: hráčův příkaz s „váhou řeči“ se pod úzkostí může na chvíli zaseknout („slova nejdou
## ven“). Nikdy se neodmítá natrvalo: další pokus je snazší a po ChoiceStrain.MAX_FAILS zaseknutích u téže
## osoby a druhu projde vždy. Jen v plném režimu duševního zdraví (ztlumeno = jen slovní označení v HUD).
## RNG se čerpá jen při šanci > 0 (klidné postavy mají průběh bit po bitu stejný jako dřív).
func _maybe_choke(cmd: Dictionary) -> bool:
	var act: Dictionary = cmd["action"]
	var kind := ChoiceStrain.kind_of(act)
	if kind == "" or _clock == null or mental == null or not content_allowed("mental_health"):
		return false
	var tgt = cmd["target"]
	var who := ""
	if tgt != null and is_instance_valid(tgt) and tgt is Node3D and _is_sim(tgt):
		who = memory_key(tgt)
	var key := ChoiceStrain.log_key(kind, who)
	var t := ChoiceStrain.tier(strain_for(kind, tgt))
	var fails: int = strain_log.fails(key, now())
	var p := ChoiceStrain.choke_chance(t, fails) if bool(mental_cfg().get("episodes", true)) else 0.0
	if p <= 0.0 or rng.randf() >= p:
		strain_log.note_success(key)
		if t >= 2 and strain_log.reward_ok(key, now()):
			_strain_overcome(t, fails)
		return false
	strain_log.note_fail(key, now())
	var h: Dictionary = ActionLibrary.get_action("hesitate").duplicate(true)
	h["strain_choke"] = kind
	h["duration"] = 3.0 + 3.0 * float(t)
	h["label"] = "Zarazí se a nic neřekne"
	current_action = h
	target = null
	mental.on_stressor("choice_freeze", 1.5 + float(t), mental_cfg())
	mood.add_moodlet("slova_nesla_ven", "Slova nešla ven", "nesvuj", -2.0 - float(t), 120.0)
	_push_thought(ChoiceStrain.choke_thought(kind, fails), "inner_strain")
	say(Grammar.form(ChoiceStrain.choke_line(kind, fails), grammar))
	_detail_dirty = true
	_begin_acting()
	return true


## Těžká věta přesto vyšla: malá expozice (mastery) a dobrý pocit. Bez úzkosti se nic nepřičítá (stupeň 2+).
func _strain_overcome(t: int, fails: int) -> void:
	var kk: float = psy.k() if psy != null else 1.0
	mental.mastery = clampf(mental.mastery + 0.008 * float(t - 1) * kk, 0.0, 1.0)
	mood.add_moodlet("dokazal_to_rict", "Povedlo se to ze sebe dostat", "spokojeny", 2.0 + 1.5 * float(t - 1), 180.0)
	_push_thought(ChoiceStrain.overcome_thought(fails), "inner_relief")
	_detail_dirty = true


# ---------------------------------------------------------------- pohyb a akce

func _walk(dm: float) -> void:
	walk_elapsed += dm
	if target == null or not is_instance_valid(target):
		_abort()
		return
	if _is_sim(target):
		var approach := bool(current_action.get("approach_only", false))
		if (approach and not target.accepts_support()) or (not approach and not target.can_join_social(self) \
				and not _clear_air_answer_only(current_action, target)):
			_abort()
			return
		var off := global_position - target.global_position
		off.y = 0.0
		if off.length() < 0.01:
			off = Vector3.RIGHT
		target_point = target.global_position + off.normalized() * SOCIAL_TALK_DIST
	# B3: postavené zdi obejít (LotNav), teprve pak jídelní stůl (DiningDetour) na aktuálním úseku.
	var leg_goal := target_point
	var lot = world.get("lot") if world != null else null
	if lot != null:
		# B4b: trasa z pohledu této postavy (zamčené dveře bez klíče = zeď); pohled se hned vrátí.
		lot.nav_viewer = String(name)
		var nv: Dictionary = LotNav.next_point(lot, global_position, target_point, _nav_cache)
		lot.nav_viewer = ""
		match String(nv["mode"]):
			"none":
				var lk := ""
				if lot.has_locks():
					lk = LotNav.lock_blocker(lot, String(name), Vector2(global_position.x, global_position.z),
						Vector2(target_point.x, target_point.z))
				if lk != "":
					_locked_out(lk)
				else:
					_nav_unreachable()
				return
			"escape":
				if not _nav_escaped:
					_nav_escaped = true
					mood.add_moodlet("zazdeny", "Zazdili mě. Musel jsem se prodrat ven", "nesvuj", -5.0, 180.0)
					say("Kdo mě sakra zazdil?!")
			"route":
				leg_goal = nv["point"]
	var route_goal: Vector3 = DiningDetour.waypoint(global_position, leg_goal)
	var to := route_goal - global_position
	to.y = 0.0
	var d := to.length()
	if d <= ARRIVE_DIST:
		if route_goal.distance_to(target_point) > ARRIVE_DIST or not leg_goal.is_equal_approx(target_point):
			# Reached a detour corner (stůl nebo B3 roh kolem zdi); re-evaluate the remaining unobstructed path.
			global_position = Vector3(route_goal.x, global_position.y, route_goal.z)
			return
		global_position = Vector3(target_point.x, global_position.y, target_point.z)
		_arrive()
		return
	var dir := to / d
	global_position += dir * minf(d, WALK_SPEED * dm)
	_face(dir)
	if walk_elapsed > MAX_WALK_MINUTES:
		_abort()


## B3: cíl je od postavy odříznutý zdmi. Předmět si zapamatuje (AI ho chvíli nebude vybírat), znejistí a vzdá to.
func _nav_unreachable() -> void:
	_remember_unreachable_target()
	mood.add_moodlet("nedostupne", "Nedá se tam dojít – samá zeď", "nesvuj", -3.0, 60.0)
	if by_player or rng.randf() < 0.5:
		say(["Tudy to nejde. Kdo sem sakra postavil zeď?", "Super. Zeď. Přesně tam, kam potřebuju.", "Tam se nedostanu."][rng.randi() % 3])
	_abort()


func _remember_unreachable_target() -> void:
	if target != null and is_instance_valid(target) and not _is_sim(target):
		nav_blocked[target.get_instance_id()] = now() + NAV_BLOCK_MINUTES
		while nav_blocked.size() > NAV_BLOCK_MAX:
			nav_blocked.erase(nav_blocked.keys()[0])


## B4b: cestu zavřely zamčené dveře. lock_key "*" = zamčeno pro všechny, jinak jméno uzlu toho, kdo se zamkl.
## Cíl si zapamatuje jako nedostupný (AI do dveří nebuší v cyklu). Osobní zámek někoho jiného bolí: moodlet,
## vzpomínka „odmítl(a) mě“ s výkladem podle vigilance, vztah −LOCKOUT_REL (nejvýš jednou za LOCKOUT_COOLDOWN
## na osobu) a zamčený uslyší bušení, když je blízko. Hra nic z toho neodměňuje ani netrestá navíc.
func _locked_out(lock_key: String) -> void:
	_remember_unreachable_target()
	var locker: Node3D = null
	if lock_key != "*" and world != null and world.has_method("find_sim"):
		locker = world.find_sim(lock_key)
	if locker == null or locker == self or not is_instance_valid(locker):
		mood.add_moodlet("zamceno", "Zamčeno. Nikdo neotevře", "nesvuj", -3.0, 60.0)
		if by_player or rng.randf() < 0.5:
			say(["Zamčeno. Bezva.", "Kdo to sakra zamkl?", "Takže sem nesmím. Dobře vědět."][rng.randi() % 3])
		_abort()
		return
	# B4b-2: zaklepat. Odpověď podle toho, proč je zamčeno (sprcha → „moment“, spí → neslyší, chce být sám/sama →
	# otevře nebo odmítne podle vztahu); vztah bolí jen odmítnutí. {} = systém soukromí vypnutý → staré chování.
	var ans := ""
	if world != null and world.has_method("privacy_knock"):
		ans = String(world.privacy_knock(self, locker).get("answer", ""))
	var lfn: String = locker.first_name()
	match ans:
		"cooldown":
			_abort()
			return
		"open":
			if target != null and is_instance_valid(target):
				nav_blocked.erase(target.get_instance_id())
			say(["Díky, %s." % lfn, "Jsem to já. …Díky.", "No konečně."][rng.randi() % 3])
			_abort()
			return
		"wait":
			if target != null and is_instance_valid(target) and nav_blocked.has(target.get_instance_id()):
				nav_blocked[target.get_instance_id()] = now() + KNOCK_WAIT_MINUTES
			mood.add_moodlet("obsazeno", "Obsazeno – musím počkat", "nesvuj", -1.0, 30.0)
			if by_player or rng.randf() < 0.5:
				say(["Dobře, počkám.", "Tak si pohni, jo?", "Fajn. Ale nech mi teplou vodu."][rng.randi() % 3])
			_abort()
			return
		"unheard":
			mood.add_moodlet("nikdo_neotvira", "Klepu a nikdo neotvírá", "nesvuj", -2.0, 60.0)
			if by_player or rng.randf() < 0.5:
				say(["Spí. Nebo dělá, že spí.", "%s? …Nic." % lfn, "Tak nic. Asi spí."][rng.randi() % 3])
			_abort()
			return
		"player":
			if by_player or rng.randf() < 0.6:
				say(["%s, otevřeš mi?" % lfn, "Klepu, %s. Jsem tady." % lfn, "%s? Můžu dál?" % lfn][rng.randi() % 3])
			_abort()
			return
	var key := String(locker.name)
	var t_now := now()
	var fresh := not _lockout_at.has(key) or t_now - float(_lockout_at[key]) >= LOCKOUT_COOLDOWN or t_now < float(_lockout_at[key])
	mood.add_moodlet("zamceno_" + key, "%s se přede mnou zamyká" % locker.first_name(), "nastvany", -4.0, 120.0)
	if fresh:
		_lockout_at[key] = t_now
		while _lockout_at.size() > 16:
			_lockout_at.erase(_lockout_at.keys()[0])
		var cur := float(relationships.get(locker.sim_name, 0.0))
		var nv := clampf(cur - LOCKOUT_REL, -100.0, 100.0)
		relationships[locker.sim_name] = nv
		note_relationship_change(locker, cur, nv)
		remember_social(locker, "rejection", 0.25, "self", interpret_intent(0.5))
		if locker.has_method("hear_knocking") and locker.global_position.distance_to(global_position) <= LOCKOUT_HEAR_DIST:
			locker.hear_knocking(self)
	# B4b-3: odmítnutí za zamčenými dveřmi a vztek → AI je může vyrazit (vzácně, max 1×/den; PrivacyHooks.ai_try_force).
	if ans == "refuse" and not by_player and world != null and world.has_method("privacy_ai_force") \
			and world.privacy_ai_force(self, locker, lock_key):
		_abort()
		return
	if by_player or rng.randf() < 0.6:
		var fn: String = locker.first_name()
		say(["%s, otevři ty zasraný dveře!" % fn, "Fajn, %s. Zamykej se přede mnou. Strašně dospělý." % fn,
			"Klepu už potřetí, %s. Vím, že tam jsi." % fn][rng.randi() % 3])
	_abort()


## B4b-3: tah zalézt po hádce do pokoje a zamknout se (0..1) pro utility AI (coping „hide“). Jen autorita, jinak 0.
func sulk_urge() -> float:
	if world == null or not is_instance_valid(world) or not world.has_method("privacy_sulk_urge"):
		return 0.0
	return clampf(float(world.privacy_sulk_urge(self)), 0.0, 1.0)


## B4b: někdo buší na dveře, za kterými se postava zamkla. Napětí, žádný vztahový trest (ten nese ten venku).
func hear_knocking(other: Node3D) -> void:
	if other == null or not is_instance_valid(other):
		return
	mood.add_moodlet("busi_na_dvere", "%s mi buší na dveře" % other.first_name(), "napjaty", -2.0, 45.0)
	if rng.randf() < 0.4:
		say(["Jdi pryč!", "Dej mi aspoň chvíli pokoj.", "Neotvírám. Nech mě bejt."][rng.randi() % 3])


## Předměty, ke kterým se postava nedávno nedostala, AI chvíli nevybírá (jinak by v cyklu narážela do zdi).
func _reachable_objects(objs: Array) -> Array:
	# (g) Odpojený proud / prázdná spíž: spotřebiče, které teď nejdou, AI ani nezkouší.
	if world != null and world.has_method("bills_object_block"):
		objs = objs.filter(func(o): return o == null or not is_instance_valid(o) or o.get("object_tag") == null \
			or world.bills_object_block(String(o.object_tag)) == "")
	if nav_blocked.is_empty():
		return objs
	var t_now := now()
	for k in nav_blocked.keys():
		if float(nav_blocked[k]) <= t_now:
			nav_blocked.erase(k)
	if nav_blocked.is_empty():
		return objs
	return objs.filter(func(o): return o == null or not is_instance_valid(o) or not nav_blocked.has(o.get_instance_id()))


func _arrive() -> void:
	if _is_sim(target) and bool(current_action.get("approach_only", false)):
		if not target.accepts_support():
			_abort()
			return
		current_action = current_action.duplicate(true)
		current_action["label"] = "Uklidňuje: " + target.first_name()
		target.receive_support_from(self)
		target._helping_me += 1
		_begin_acting()
		return
	if _is_sim(target):
		var partner: Node3D = target
		if not partner.can_join_social(self):
			# „Vyříkat si to“ bez napětí / hned po pokusu druhého nepřerušuje – odpověď přijde i zaneprázdněnému.
			if _clear_air_answer_only(current_action, partner):
				_start_clear_air(partner, current_action.duplicate(true))
				return
			_abort()
			return
		_start_social(partner)
		return
	_begin_acting()


func _begin_acting() -> void:
	if bool(current_action.get("away", false)) and not away:
		# Server/offline zapíše začátek směny; když už nejde (pozdě, nemocenská…), postava zůstane doma.
		# K2: kšeft (fuška načerno / překupování / krádež) odchází stejně jako směna, ale zapisuje ho HustleHooks.
		var hustle_go := bool(current_action.get("hustle", false))
		# (a) Terapie: sezení odchází stejně, zapisuje ho TherapyHooks (termín, platba).
		var therapy_go := bool(current_action.get("therapy", false))
		# (b) Hospoda U Viaduktu: odchod zapisuje PubHooks (otevřeno, věk, zákaz, peníze / útrata, kolik piv).
		var pub_go := bool(current_action.get("pub", false))
		var bg: Dictionary = {}
		if pub_go:
			bg = world.pub_begin(self, String(current_action.get("id", ""))) if world != null and world.has_method("pub_begin") else {}
		elif hustle_go:
			bg = world.hustle_begin(self, String(current_action.get("id", ""))) if world != null and world.has_method("hustle_begin") else {}
		elif therapy_go:
			bg = world.therapy_begin(self, String(current_action.get("id", ""))) if world != null and world.has_method("therapy_begin") else {}
		else:
			bg = world.career_begin(self, String(current_action.get("id", ""))) if world != null and world.has_method("career_begin") else {}
		if not bool(bg.get("ok", false)):
			_abort()
			return
		if hustle_go or therapy_go or pub_go:
			if String(bg.get("line", "")) != "":
				say(String(bg["line"]))
		else:
			say(ActionLibrary.random_line("work_leave", rng))
		_go_away()
	# (g) Bez proudu nejde televize, sporák ani pás; bez peněz na jídlo není z čeho vařit. Sprcha jde – studená.
	if target != null and is_instance_valid(target) and target.get("object_tag") != null and world != null \
			and world.has_method("bills_object_block"):
		var ob: String = world.bills_object_block(String(target.object_tag))
		if ob != "":
			say(world.bills_block_text(ob))
			_abort()
			return
		if String(target.object_tag) == "shower" and world.has_method("bills_power_off") and world.bills_power_off():
			mood.add_moodlet("studena_sprcha", "Studená sprcha – nemáme proud na teplou vodu", "nesvuj", -5.0, 120.0)
	# (g) Hazard: vsadit nejde (rejstřík, denní limit, prázdný rozpočet) → postava to vzdá hned.
	if bool(current_action.get("gambling", false)) and world != null and world.has_method("gambling_active") \
			and world.gambling_active():
		var gb: String = world.gambling_command_block(self, String(current_action.get("id", "")))
		if gb != "":
			say(gendered(world.gambling_block_text(gb)))
			_abort()
			return
	state = State.ACTING
	action_elapsed = 0.0
	var id: String = current_action["id"]
	action_counts[id] = int(action_counts.get(id, 0)) + 1
	for t in current_action.get("tags", []):
		last_tag_time[t] = _clock.total_minutes
		mood.remove_moodlet("craving_" + t)
	if target != null and is_instance_valid(target) and target.get("object_tag") != null:
		psy.memory.cue("", now(), String(target.object_tag))
	if target != null and is_instance_valid(target):
		if target.has_method("get_pose_position") and current_action.get("posture", "stand") != "stand":
			global_position = target.get_pose_position(self)
		var look := target.global_position - global_position
		look.y = 0.0
		if look.length() > 0.05:
			_face(look.normalized())
		if current_action.get("posture", "stand") == "lie":
			rotation.y = target.rotation.y
		elif current_action.get("posture", "stand") == "sit" and target.get("object_tag") != null:
			# Watch TV faces the TV from the sofa; relaxing faces the sofa's front.
			if target.object_tag == "sofa":
				rotation.y = target.rotation.y
			elif target.object_tag == "tv":
				rotation.y = target.rotation.y + PI
	# C5-fin: oblečení podle situace (spát → na spaní, cvičit → sport, směna → pracovní, přes den zpět).
	_outfit_on_action_start()
	# B4b-2: soukromá činnost (sprcha, stažení do postele, spánek) → případně zamknout dveře místnosti.
	if world != null and world.has_method("privacy_action_started"):
		world.privacy_action_started(self, current_action)
	# (a) Vlastní místa: uléhání do vlastní / cizí postele, vytlačení z vlastní, noci na gauči (TerritoryHooks).
	if world != null and world.has_method("territory_action_started"):
		world.territory_action_started(self, current_action, target)
	action_started.emit(self, current_action)


func _act(dm: float) -> void:
	action_elapsed += dm
	# Consent and capacity remain revocable for the ENTIRE encounter; expiry,
	# coercion, panic or either partner withdrawing ends it without completion.
	if current_action.get("id", "") == "adult_consensual_sex":
		var gs := get_node_or_null("/root/GameSettings")
		var enable: bool = gs != null and gs.allows_content("adult_intimacy")
		if social_partner == null or not is_instance_valid(social_partner) or not bool(
				AdultIntimacy.check(world, self, social_partner, now(), enable).get("ok", false)):
			_finish(true)
			return
	# Before hygiene actually becomes critical, an autonomous character can
	# interrupt a long interruptible task (e.g. cooking) and seek a shower.
	# Only interrupt when a shower is AVAILABLE, never while being controlled
	# by a player, in an involuntary action, or already restoring hygiene.
	# _finish(true) preserves object reservation and interruption semantics.
	if not by_player and social_partner == null and action_elapsed > 10.0 \
			and bool(current_action.get("interruptible", true)) \
			and not bool(current_action.get("involuntary", false)) \
			and not bool(current_action.get("system", false)) \
			# A negative hygiene effect (e.g. workout) worsens, not solves, dirtiness.
			and float(current_action.get("effects", {}).get("hygiene", 0.0)) <= 0.0 \
			and float(current_action.get("rate", {}).get("hygiene", 0.0)) <= 0.0 \
			and float(needs.values["hygiene"]) < Planner.HYGIENE_INTERRUPT_AT \
			and world != null:
		var care := Planner.urgent_hygiene_plan(self, world.get_smart_objects())
		if not care.is_empty():
			_finish(true)
			# Replan at the next clock tick, after normal object release.
			think_cooldown = 0.0
			return
	var dur: float = float(current_action.get("duration", 30.0))
	var eff: Dictionary = current_action.get("effects", {})
	# B1: kvalita koupeného předmětu (bazarová matrace, rozvrzaný gauč…) mění kladné přírůstky komfortu,
	# energie a zábavy. Výchozí nábytek má 1,0 → beze změny.
	var oq := _object_quality()
	for k in eff:
		var dv: float = float(eff[k]) * dm / dur
		if k == "fun" and dv > 0.0:
			dv *= mental.dep.fun_mult()  # anhedonie: totéž baví méně
		if oq != 1.0 and dv > 0.0 and k in ["fun", "comfort", "energy"]:
			dv *= oq
		if k == "hunger" and dv > 0.0:
			body_drift.note_intake(dv, float(needs.values["hunger"]), action_elapsed <= dm + 0.0001)  # (a) jídlo bez hladu → BodyDrift
		needs.add(k, dv)
	body_drift.note_activity(String(current_action.get("id", "")), current_action.get("tags", []), dm)
	var rate: Dictionary = current_action.get("rate", {})
	var sq: float = mental.sleep_quality() if current_action.get("tags", []).has("sleep") else 1.0
	if sq != 1.0 and not psy.mood.is_empty():
		sq *= psy.mood.sleep_rate_mult(psy.k())  # zvýšená fáze: méně spánku stačí
	if sq != 1.0 and psy.psychosis.activity > 0.0:
		sq *= psy.psychosis.sleep_quality_mult()
	if sq != 1.0 and not psy.subs.is_empty():
		sq *= psy.subs.sleep_quality_mult(now(), _clock.get_hour())  # káva, Jiskra a hraní před spaním spánek zhorší
	if sq != 1.0 and (not psy.voice.loops.is_empty() or psy.voice.hopelessness > 0.0):
		sq *= psy.voice.sleep_quality_mult()  # přemítání a beznaděj zhoršují spánek
	if sq != 1.0 and not psy.betrayal.is_empty():
		sq *= psy.betrayal.sleep_quality_mult(psy.k(), now())  # zrada se vrací v noci
	if sq != 1.0 and psy.trauma.has_imprints():
		sq *= psy.trauma.sleep_quality_mult(psy.k(), now())  # napětí a špatné sny
	if not psy.socdep.is_neutral():
		sq *= psy.socdep.sleep_mult(psy.k())  # dlouhá samota: mělčí spánek, horší usínání
	if current_action.get("tags", []).has("sleep") and target != null and is_instance_valid(target) and world != null \
			and world.has_method("territory_sleep_mult"):
		sq *= float(world.territory_sleep_mult(self, target))  # cizí postel / jinde než ve své: spí se hůř
	for k in rate:
		var rv: float = float(rate[k]) * dm / 60.0 * (sq if k == "energy" else 1.0)
		if oq != 1.0 and rv > 0.0 and k in ["fun", "comfort", "energy"]:
			rv *= oq
		needs.add(k, rv)
	# Panická ataka končí, když odezní aktivace (řídí MentalState).
	if bool(current_action.get("involuntary", false)) and not mental.panic_active:
		_finish(false)
		return
	# Pomoc při atace končí, když se postava uklidnila.
	if bool(current_action.get("approach_only", false)):
		if target == null or not is_instance_valid(target) or not target.accepts_support():
			_finish(false)
			return
	# K1: budík – spící postava vstane, když jí za chvíli začíná směna (a dnes do práce jít má).
	if action_elapsed > 30.0 and current_action.get("tags", []).has("sleep") and world != null \
			and world.has_method("career_alarm") and world.career_alarm(self):
		mood.add_moodlet("budik", "Zvonil budík", "unaveny", -3.0, 60.0)
		_finish(false)
		return
	# Spánek do plna – ale v noci se nevstává (jen ráno nebo přes den).
	var uf: String = current_action.get("until_full", "")
	if uf != "" and needs.values[uf] >= 99.0 and action_elapsed > 30.0:
		var h: int = _clock.get_hour()
		if not current_action.get("tags", []).has("sleep") or (h >= 6 and h < 22):
			_finish(false)
			return
	# Spánek přes den jen do 75 % – aby postava večer zase usnula a rytmus se srovnal.
	if current_action.get("tags", []).has("sleep") and action_elapsed > 30.0:
		var hh: int = _clock.get_hour()
		if hh >= 9 and hh < 21 and needs.values["energy"] >= 75.0:
			_finish(false)
			return
	if action_elapsed >= dur:
		_finish(false)
		return
	# Roztěkanost: autonomní soustředěná činnost může „vyšumět“ (nikdy hráčův příkaz, nikdy rozhovor).
	if not by_player and social_partner == null and not psy.is_neutral() and not bool(current_action.get("away", false)):
		var lam: float = psy.neuro.drift_hazard(current_action, by_player, action_elapsed, psy.k())
		if lam > 0.0 and psy.rng.randf() < 1.0 - exp(-lam * dm):
			mood.add_moodlet("nd_odbihani", "Myšlenky mi utekly jinam", "nesvuj", -2.0, 60.0)
			_finish(true)
			return
	if social_partner != null:
		if not is_instance_valid(social_partner) or social_partner.social_partner != self:
			_finish(false)
			return
	# Kritická potřeba přeruší akci, která ji neřeší (např. hlad během televize nebo spánku).
	if action_elapsed > 10.0:
		var low: String = needs.lowest()
		var limit := 8.0 if current_action.get("interruptible", true) else 3.0
		# Spánek budí jen tělo (hlad), ne samota, nuda nebo nepohodlí – jinak se z osamělosti
		# stane nespavost, která roztočí spirálu vyčerpání a stresu.
		var sleeping_now: bool = current_action.get("tags", []).has("sleep")
		if sleeping_now:
			if needs.values["hunger"] < limit:
				_finish(true)
		elif needs.values[low] < limit and not eff.has(low) and not rate.has(low):
			_finish(true)


## Kvalita cílového předmětu (SmartObject.quality, B1), 1,0 pro postavy, výchozí nábytek a akce bez cíle.
func _object_quality() -> float:
	if target == null or not is_instance_valid(target):
		return 1.0
	var q: Variant = target.get("quality")
	if typeof(q) != TYPE_FLOAT and typeof(q) != TYPE_INT:
		return 1.0
	return clampf(float(q), 0.5, 1.5)


func _finish(interrupted: bool) -> void:
	var id: String = current_action.get("id", "")
	# K1: pracovní akce – podíl odpracovaného, důvod přerušení; postava v práci se nejdřív vrátí domů.
	var career_act: Dictionary = current_action if bool(current_action.get("career", false)) else {}
	var career_frac := clampf(action_elapsed / maxf(float(current_action.get("duration", 30.0)), 1.0), 0.0, 1.0) if interrupted else 1.0
	var career_reason := _interrupt_reason if interrupted else ""
	# (g) Peněžní akce (účty, půjčky, podpora): výsledek vyhodnotí BillsHooks po dokončení.
	var money_act: Dictionary = current_action if bool(current_action.get("money", false)) else {}
	# (g) Hazard – přiznání / sebevyloučení: výsledek vyhodnotí GamblingHooks po dokončení.
	var gambling_exit: Dictionary = current_action if bool(current_action.get("gambling_exit", false)) else {}
	# K2 Šedá ekonomika: kšeft (podíl doby venku) i přiznání / slib vyhodnotí HustleHooks po dokončení.
	var hustle_act: Dictionary = current_action if bool(current_action.get("hustle", false)) or bool(current_action.get("hustle_exit", false)) else {}
	# (a) Terapie: sezení (podíl doby venku), objednání, úkol, ukončení, říct doma – vyhodnotí TherapyHooks.
	var therapy_act: Dictionary = current_action if bool(current_action.get("therapy", false)) else {}
	# (b) Hospoda: piva, společnost, útrata, scény – vyhodnotí PubHooks po návratu.
	var pub_act: Dictionary = current_action if bool(current_action.get("pub", false)) else {}
	_interrupt_reason = ""
	if away:
		_come_back()
	# C5-fin: ruční převlečení (dress_*) / návrat k oblékání podle situace (dress_auto).
	if not interrupted and (OutfitSituation.MANUAL_ACTIONS.has(id) or id == OutfitSituation.AUTO_ACTION):
		_outfit_manual_finished(id)
	# C7c: dokončená akce může naplnit životní aspiraci (moodlet „Žiju podle sebe“).
	if not interrupted:
		_aspiration_finished(id)
	# (g) Kronika: dokončené činnosti, které patří do příběhu dne; „Píše si deník“ zápis skutečně napíše.
	if not interrupted:
		_chronicle_action(id)
	if id == "adult_consensual_sex" and not interrupted and not _intimacy_resolved:
		var gs := get_node_or_null("/root/GameSettings")
		var enabled: bool = gs != null and gs.allows_content("adult_intimacy")
		var partner: Node3D = social_partner
		var result := AdultIntimacy.commit(world, self, partner, now(), enabled)
		if bool(result.get("ok", false)):
			_intimacy_resolved = true
			partner._intimacy_resolved = true
			# Sensitive sexual facts are never written to replicated memories.
			# Mimo vlastní vztah je to nevěra (Infidelity eviduje jen to, že k zradě došlo, ne podrobnosti).
			_infidelity_after_intimacy(partner)
		else:
			interrupted = true
	if id == "adult_consensual_sex" and interrupted:
		intimacy.revoke_consent(String(social_partner.name) if social_partner != null and is_instance_valid(social_partner) else "")
		if social_partner != null and is_instance_valid(social_partner):
			social_partner.intimacy.revoke_consent(String(name))
	var dur: float = maxf(float(current_action.get("duration", 30.0)), 1.0)
	var cop: String = current_action.get("coping", "")
	if cop != "":
		var frac := clampf(action_elapsed / dur, 0.0, 1.0) if interrupted else 1.0
		var cctx := {"now": now(), "energy": needs.values["energy"], "hunger": needs.values["hunger"],
			"day": _clock.get_day(), "cfg": mental_cfg()}
		if social_partner != null and is_instance_valid(social_partner):
			cctx["rel"] = float(relationships.get(social_partner.sim_name, 0.0))
			cctx["dismissed"] = _confide_dismissed
		last_coping_result = mental.apply_coping(cop, frac, cctx)
		last_coping_result["id"] = cop
		# Sociální deprivace: svěřit se (a být vyslechnut/a) je nejsilnější kvalitní kontakt.
		if cop == "confide" and social_partner != null and is_instance_valid(social_partner) and not _confide_dismissed and frac > 0.3:
			socdep_contact("confide", social_partner, frac)
		# (a) Zúžené volby: dokončená příprava (dech, procházka, deník) na chvíli uleví těžkým větám.
		if frac > 0.5 and ChoiceStrain.STEADY_COPINGS.has(cop) and _clock != null:
			strain_log.steady(now())
			_detail_dirty = true
		# Trauma: deník a odborná pomoc zpracovávají, dech uzemní vlnu napětí.
		if frac > 0.5:
			if cop == "journal":
				_trauma_support(0.25, null)
			elif cop == "seek_help":
				_trauma_support(1.0, null)
			elif cop == "breathe":
				_trauma_grounding()
		# Řešení přemítání: deník je jedna z cest, odborná pomoc uleví i beznaději.
		if cop == "journal" and frac > 0.5:
			psy.voice.resolve("", 0.3)
			_betrayal_support(0.25, null)
		elif cop == "seek_help" and frac > 0.5:
			_betrayal_support(1.0, null)
			if not psy.psychosis.is_empty():
				psy.psychosis.on_help(now())
			psy.voice.resolve("", 0.3)
			psy.voice.hopelessness *= 0.6
			inner_positive("hope", null)
		_detail_dirty = true
	if bool(current_action.get("involuntary", false)) and not interrupted:
		mental.end_panic()
	if bool(current_action.get("approach_only", false)) and target != null and is_instance_valid(target):
		target._helping_me = maxi(target._helping_me - 1, 0)
	if not interrupted and social_partner != null and is_instance_valid(social_partner) \
			and current_action.get("tags", []).has("social") and cop == "":
		var th: String = mental.on_social_completed(_social_positive, _social_arousal_start,
			social_partner.sim_name, social_partner.grammar, now(), mental_cfg())
		if psy.social_anxiety > 0.0:
			# Přehrávání rozhovoru: z dat (proběhl rozhovor s někým), ne náhodná výplň.
			_push_thought(psy.voice.trigger("worry", memory_key(social_partner), social_partner.sim_name,
				0.25 * psy.social_anxiety * (0.6 if _social_positive else 1.2), now(), psy.k()), "inner_worry")
		if th != "":
			_detail_dirty = true
		# Perceived rejection is independent of intrusive-thought PRESENTATION settings.
		# A good chat may still be misread; this is not evidence of actual rejection.
		if _social_positive and id == "chat" and rng.randf() < perceived_rejection_chance():
			_on_rejection_cue("perceived", social_partner, 0.7)
		# Sociální deprivace: kvalitní kontakt jen z dobrého rozhovoru; nepovedený je povrchní, urážka/nátlak nic.
		var sk := socdep_kind(current_action, _social_positive)
		if sk != "":
			socdep_contact(sk, social_partner)
	if not interrupted and id == "text_friend":
		socdep_contact("text", null)
	if not interrupted and not bool(current_action.get("system", false)) and not bool(current_action.get("involuntary", false)):
		_experience_finished()
	if not interrupted:
		var ml: Array = current_action.get("moodlet", [])
		if ml.size() == 5:
			if float(ml[3]) > 0.0:
				emotions.impulse("activity_good", "", clampf(joy_capacity(), 0.0, 1.0))
			elif float(ml[3]) < 0.0:
				emotions.impulse("activity_bad")
			var scale := Traits.moodlet_multiplier(trait_profile, current_action.get("tags", []))
			if float(ml[3]) > 0.0:
				scale *= joy_capacity()  # liking: prožitá radost (anhedonie a stres ji tlumí, citlivost postavy)
			mood.add_moodlet(ml[0], ml[1], ml[2], float(ml[3]) * scale, float(ml[4]))
			# Do paměti jen silné zážitky (např. gurmánovo vaření).
			var mem = current_action.get("memory", null)
			if mem != null and float(ml[3]) * scale >= MEMORABLE_STRENGTH:
				remember(String(mem))
	_psyche_after_finish(id, interrupted, cop)
	if not psy.ocd.is_empty():
		_ocd_after_finish(id, interrupted)
	if psy.eating.active() and not interrupted and (current_action.get("tags", []) as Array).has("food"):
		var g: float = psy.eating.after_meal(now())
		if g < 0.0:
			mood.add_moodlet("ed_vycitky", "Výčitky po jídle", "smutny", g, 180.0)
			if psy.eating.body_image > 0.5 and world != null:
				for o in world.get_sims():
					if o != self and o.has_method("command") and float(o.relationships.get(sim_name, 0.0)) >= 25.0 \
							and o.global_position.distance_to(global_position) < 6.0 and not o._is_sleeping():
						o.mood.add_moodlet("ed_obava_" + String(name), "Bojím se o: " + first_name(), "uzkostny", -3.0, 240.0)
	if psy.eating.active() and not interrupted and (cop == "confide" and not _confide_dismissed or cop == "seek_help"):
		psy.eating.on_support(1.0 if cop == "seek_help" else 0.6)
	# (g) Hazard se skutečnými penězi: sázku vyhodnotí GamblingHooks (vklad, výsledek, prožitek); obecné
	# Substances.on_use se pak nevolá – bez vkladu (blokace) se nic nepočítá.
	var gamble_handled := false
	if id == "gamble" and world != null and world.has_method("gambling_active") and world.gambling_active():
		world.gambling_finished(self, interrupted)
		gamble_handled = true
	if not gamble_handled and (id == "drink" or id == "cut_down" or String(current_action.get("substance", "")) != ""):
		_substance_after_finish(id, interrupted)
	_leave_target()
	var partner := social_partner
	social_partner = null
	if partner != null and is_instance_valid(partner) and partner.social_partner == self:
		partner._finish(interrupted if id == "adult_consensual_sex" else false)
	last_action_id = id
	_intimacy_resolved = false
	current_action = {}
	target = null
	state = State.IDLE
	think_cooldown = rng.randf_range(1.0, 4.0)
	if not career_act.is_empty() and world != null and world.has_method("career_finished"):
		world.career_finished(self, career_act, career_frac, interrupted, career_reason)
	if not money_act.is_empty() and world != null and world.has_method("bills_finished"):
		world.bills_finished(self, money_act, interrupted)
	if not gambling_exit.is_empty() and world != null and world.has_method("gambling_exit_finished"):
		world.gambling_exit_finished(self, gambling_exit, interrupted)
	if not hustle_act.is_empty() and world != null and world.has_method("hustle_finished"):
		world.hustle_finished(self, hustle_act, career_frac, interrupted)
	if not therapy_act.is_empty() and world != null and world.has_method("therapy_finished"):
		world.therapy_finished(self, therapy_act, career_frac, interrupted)
	if not pub_act.is_empty() and world != null and world.has_method("pub_finished"):
		world.pub_finished(self, pub_act, career_frac, interrupted)
	action_finished.emit(self, id, interrupted)


## Dokončená akce: prožitek vs. očekávání (učení wanting) a behaviorální aktivace.
func _experience_finished() -> void:
	var id: String = current_action.get("id", "")
	var tags: Array = current_action.get("tags", [])
	var prior := ActionLibrary.hedonic_prior(current_action) * Traits.moodlet_multiplier(trait_profile, tags)
	var res := {}
	if prior > 0.0:
		res = mental.dep.experience(id, prior)
	var eff := ActionLibrary.effort(current_action)
	var relief := 0.0
	if eff >= 0.1:
		relief = mental.dep.on_activity(id, eff, float(res.get("surprise", 0.0)), now())
	if float(res.get("surprise", 0.0)) > 3.0 and mental.dep.pessimism > 0.3:
		mood.add_moodlet("lepsi_nez_cekal", gendered("Bylo to lepší, než jsem čekal(a)"), "spokojeny", 5.0, 180.0)
		inner_positive("hope", null)
	if float(res.get("surprise", 0.0)) < -4.0:
		emotions.impulse("activity_bad", "", 0.5)
	last_experience = res.duplicate()
	last_experience["id"] = id
	last_experience["relief"] = relief


func _abort() -> void:
	if current_action.get("id", "") == "adult_consensual_sex" and target != null and is_instance_valid(target) and _is_sim(target):
		intimacy.revoke_consent(String(target.name))
		target.intimacy.revoke_consent(String(name))
	_leave_target()
	last_action_id = current_action.get("id", "")
	current_action = {}
	target = null
	state = State.IDLE
	think_cooldown = rng.randf_range(2.0, 5.0)


func _leave_target() -> void:
	if target != null and is_instance_valid(target) and target.has_method("release"):
		if current_action.get("posture", "stand") != "stand" and state == State.ACTING:
			global_position = target.get_use_position(self)
		target.release(self)


## Touhy povahy: když postava dlouho nedělá, co potřebuje (Aktivní – pohyb), znervózní.
func _check_cravings() -> void:
	for c in Traits.cravings(trait_profile):
		var tag: String = c[0]
		var since: float = _clock.total_minutes - float(last_tag_time.get(tag, _clock.total_minutes))
		if since > float(c[1]) * 60.0:
			mood.add_moodlet("craving_" + tag, c[2], c[3], float(c[4]), 5.0)


# ---------------------------------------------------------------- sociální

func _is_sim(n: Node) -> bool:
	return n != null and n.has_method("can_join_social")


func can_join_social(_asker: Node3D) -> bool:
	if social_partner != null:
		return false
	# Postava plní příkaz svého hráče – nikdo (AI ani jiný hráč) ji nepřeruší.
	if by_player and state != State.IDLE:
		return false
	if needs.values["energy"] < 5.0:
		return false
	if state == State.ACTING:
		return bool(current_action.get("interruptible", true))
	if state == State.WALKING and _is_sim(target):
		return false
	return true


## Postava přeruší, co dělá, a připojí se k rozhovoru.
func join_social(partner: Node3D, action: Dictionary) -> void:
	if state != State.IDLE:
		_leave_target()
	if state == State.ACTING and bool(current_action.get("approach_only", false)) and target != null and is_instance_valid(target):
		target._helping_me = maxi(target._helping_me - 1, 0)
	if state == State.ACTING and current_action.has("id"):
		# Přerušená akce musí skončit i pro posluchače (zvuky objektů, statistiky).
		action_finished.emit(self, String(current_action["id"]), true)
		if not (current_action.get("tags", []) as Array).has("social"):
			_routine_disrupted()
	by_player = false
	current_action = action
	target = partner
	social_partner = partner
	state = State.ACTING
	action_elapsed = 0.0
	action_counts["chat"] = int(action_counts.get("chat", 0)) + 1
	_social_arousal_start = mental.aversive_arousal()
	_social_positive = true
	_confide_dismissed = false
	_face((partner.global_position - global_position).normalized())
	action_started.emit(self, current_action)


## `to` = komu je replika určena (C7c): značky adresáta {t}, {t:a}… vyplní IdentitySpeech podle jeho jména,
## přezdívky (jen při blízkém vztahu) a gramatického rodu. Bez adresáta se značky odstraní.
func say(text: String, to = null) -> void:
	if IdentitySpeech.has_addressee_tokens(text):
		speech = IdentitySpeech.resolve(text, grammar, address_for(to))
	else:
		speech = gendered(text)
	speech_until = _clock.total_minutes + SPEECH_MINUTES
	if speech != "":
		speech_started.emit(self, speech)


func _start_social(partner: Node3D) -> void:
	var social_id: String = String(current_action.get("id", ""))
	# Setkání je podnět: oživí (omezeně) vzpomínky na toho člověka u obou.
	psy.memory.cue(memory_key(partner), now())
	if partner.get("psy") != null:
		partner.psy.memory.cue(memory_key(self), now())
	_social_anxiety_before(partner)
	# Zvýšená fáze: rychlá, překotná řeč (jen replika, nic se nevynucuje).
	if not psy.mood.is_empty() and psy.mood.elevation() > 0.35 and psy.rng.randf() < psy.mood.elevation():
		say(psy.mood.LINES_UP[psy.rng.randi_range(0, psy.mood.LINES_UP.size() - 1)])
	# A sexual encounter is possible ONLY with two independent, current, freely
	# given offers. The check also binds adult age to server CharacterData.
	if social_id == "adult_consensual_sex":
		var gs := get_node_or_null("/root/GameSettings")
		var enabled: bool = gs != null and gs.allows_content("adult_intimacy")
		var ok: Dictionary = AdultIntimacy.check(world, self, partner, now(), enabled)
		if not bool(ok.get("ok", false)):
			_abort()
			return
		if not intimacy.extend_started_encounter(String(partner.name), now(), 45.0) or not partner.intimacy.extend_started_encounter(String(name), now(), 45.0):
			_abort()
			return
		var act: Dictionary = current_action.duplicate(true)
		act["label"] = "Soukromá chvíle"
		var other_act: Dictionary = act.duplicate(true)
		other_act["label"] = "Soukromá chvíle"
		partner.join_social(self, other_act)
		social_partner = partner
		_intimacy_resolved = false
		partner._intimacy_resolved = false
		current_action = act
		_begin_acting()
		return
	var pressure_kind: String = String(current_action.get("pressure_kind", ""))
	if SocialPressure.KINDS.has(pressure_kind):
		var act: Dictionary = current_action.duplicate(true)
		if not SocialPressure.apply(pressure_kind, self, partner, now()):
			_abort()
			return
		partner.remember_social(self, "pressure", clampf(float(SocialPressure.SEVERITY[pressure_kind]) / 15.0, 0.2, 1.0),
			"self", "intended")
		say(ActionLibrary.random_line(pressure_kind, rng))
		act["label"] = "V konfliktním rozhovoru s: " + partner.first_name()
		var other_act: Dictionary = act.duplicate(true)
		other_act["label"] = "Reaguje na konfliktní rozhovor s: " + first_name()
		other_act["effects"] = {}
		partner.join_social(self, other_act)
		_social_positive = false
		partner._social_positive = false
		conversation.emit(self, partner, {"success": false, "argued": false,
			"outcome": pressure_kind, "avg_mood": (mood.value + partner.mood.value) * 0.5,
			"complaint": "", "deescalated": false, "p": 0.0})
		current_action = act
		social_partner = partner
		_begin_acting()
		return
	var forced: String = current_action.get("forced_outcome", "")
	var act: Dictionary = current_action.duplicate(true)
	var partner_act: Dictionary
	_social_arousal_start = mental.aversive_arousal()
	_social_positive = true
	_confide_dismissed = false
	if String(act.get("coping", "")) == "confide":
		_start_confide(partner, act)
		return
	if String(act.get("id", "")) == "apologize":
		_start_apology(partner, act)
		return
	if String(act.get("id", "")) == "clear_air":
		_start_clear_air(partner, act)
		return
	if String(act.get("id", "")) == "come_out":
		_start_come_out(partner, act)
		return
	if bool(act.get("chapter_echo", false)):
		_start_echo(partner, act)
		return
	if bool(act.get("clinic_secret", false)):
		_start_clinic_secret(partner, act)
		return
	if bool(act.get("clinic_tell", false)):
		_start_clinic_tell(partner, act)
		return
	if String(act.get("id", "")) == "ask_out":
		_start_ask_out(partner, act)
		return
	if String(act.get("id", "")) == "break_up":
		_start_break_up(partner, act)
		return
	if String(act.get("id", "")) == "flirt":
		_start_flirt(partner, act)
		return
	if String(act.get("id", "")) == "secret_date":
		_start_secret_date(partner, act)
		return
	if String(act.get("id", "")) == "confront_cheating":
		_start_confront_cheating(partner, act)
		return
	if String(act.get("id", "")) == "slander_rival":
		_start_slander(partner, act)
		return
	if String(act.get("id", "")) == "bury_hatchet":
		_start_hatchet(partner, act)
		return
	if String(act.get("id", "")) in ["confront_gossip", "deny_gossip"]:
		_start_gossip_talk(partner, act)
		return
	if forced == "negative" and _clock.total_minutes - float(partner.insulted_by.get(sim_name, -1.0e9)) < INSULT_IGNORE_MINUTES:
		# Opakovaná urážka v krátké době: oběť se otočí a odejde. Útočník nadává do prázdna,
		# oběť to jen otráví – nepřeruší ji to (ochrana proti „zamykání“ cizí postavy).
		act["label"] = "Nadává do prázdna"
		act["duration"] = 6.0
		act["effects"] = {}
		say(ActionLibrary.random_line("insult", rng, true), partner)
		partner.mood.add_moodlet("obtezuje_" + String(name), "Obtěžuje mě: " + first_name(), "nastvany", -6.0, 120.0)
		var rel: float = float(partner.relationships.get(sim_name, 0.0))
		partner.relationships[sim_name] = clampf(rel - 2.0, -100.0, 100.0)
		partner._detail_dirty = true
		current_action = act
		target = null
		_begin_acting()
		return
	if forced == "negative":
		# Urážka (příkaz hráče) – vždy konflikt, trvalý dopad na vztah.
		partner.insulted_by[sim_name] = _clock.total_minutes
		act["label"] = "Uráží: " + partner.first_name()
		partner_act = act.duplicate(true)
		partner_act["label"] = "Hádá se s: " + first_name()
		partner_act["effects"] = {"social": 2.0, "fun": -8.0}
		say(ActionLibrary.random_line("insult", rng, true), partner)
		_social_outcome(partner, -rng.randf_range(9.0, 15.0), "insult")
		var cw_i = _cold_war()
		if cw_i != null:
			cw_i.note(sim_name, partner.sim_name, "insult", now())
		partner.join_social(self, partner_act)
		_social_positive = false
		partner._social_positive = false
		# Replika oběti mluví o útočníkovi – rod („řekl/řekla“) podle útočníka.
		partner.say(ActionLibrary.random_line("insulted", rng, true).replace("(a)", Grammar.past(grammar)), self)
	else:
		# Chemie: povahy + nálady + dosavadní vztah (+ stížnost z domácnosti). Může to být i hádka.
		var complaint := maybe_swallow(take_complaint(partner), partner)
		var p := talk_success_chance(partner, complaint)
		if complaint != "":
			say(ActionLibrary.random_line("complaint_" + complaint, rng))
		var success := rng.randf() < p
		# Volitelný modulátor (--fccs, jen headless experiment): výsledek smíchá s FCCS mozkem partnera.
		if social_oracle != null:
			var od: Dictionary = social_oracle.decide(self, partner, p, complaint)
			if not od.is_empty():
				success = bool(od["success"])
		# De-eskalace: posluchač v dobré náladě ostrý tón občas přejde a odpoví smířlivě.
		var deesc := false
		if not success and rng.randf() < deescalation_chance(partner):
			success = true
			deesc = true
		# A conversation which was not pleasant is not necessarily an argument:
		# awkward silence, a misunderstanding, or a real fight have different impact.
		var outcome := "chat" if success else "argue"
		if not success and rng.randf() < 0.36:
			outcome = "awkward" if rng.randf() < 0.5 else "misunderstanding"
		if success:
			act["label"] = "Povídá si s: " + partner.first_name()
			_social_outcome(partner, rng.randf_range(2.0, 6.0), "chat")
			# Veřejné vyjádření názoru jen s mind volbou „říkat názory nahlas“ (vlastní RNG rozšíření).
			if complaint == "" and psy.worldview.voice_opinions and psy.rng.randf() < 0.25:
				var line: String = psy.worldview.opinion_line(psy.worldview.top_topic())
				if line != "":
					say(line)
			if complaint != "":
				# A complaint can be heard and resolved without an argument.
				ledger.soften(partner.sim_name, COMPLAINT_SOFTEN)
				partner.say(ActionLibrary.random_line("complaint_ok", partner.rng))
			elif deesc:
				partner.say(ActionLibrary.random_line("deescalate", partner.rng))
		elif outcome == "argue":
			act["label"] = "Hádá se s: " + partner.first_name()
			act["effects"] = {"social": 8.0, "fun": -6.0}
			act["duration"] = 15.0
			if complaint == "":
				say(ActionLibrary.random_line("argue", rng, true), partner)
			_social_outcome(partner, -rng.randf_range(5.0, 10.0), "argue")
		else:
			act["label"] = ("Rozhovor vyšuměl s: " if outcome == "awkward" else "Nedorozumění s: ") + partner.first_name()
			act["effects"] = {"social": 5.0, "fun": -1.0 if outcome == "awkward" else -3.0}
			act["duration"] = 12.0
			if complaint == "":
				say(ActionLibrary.random_line(outcome, rng))
			_social_outcome(partner, -0.3 if outcome == "awkward" else -1.4, outcome)
		partner_act = act.duplicate(true)
		partner_act["label"] = act["label"].split(":")[0] + ": " + first_name()
		partner.join_social(self, partner_act)
		_social_positive = success
		partner._social_positive = success
		if not success:
			partner.say(ActionLibrary.random_line(outcome, partner.rng))
		conversation.emit(self, partner, {"success": success, "argued": outcome == "argue",
			"outcome": outcome, "avg_mood": (mood.value + partner.mood.value) * 0.5,
			"complaint": complaint, "deescalated": deesc, "p": p})
	current_action = act
	social_partner = partner
	_begin_acting()


## Šance, že běžný rozhovor s `partner` dopadne dobře (0,08..0,92). complaint = téma stížnosti.
func talk_success_chance(partner: Node3D, complaint := "") -> float:
	var friendship: float = float(relationships.get(partner.sim_name, 0.0))
	var p := TALK_BASE
	p += Traits.chemistry(trait_profile) + Traits.chemistry(partner.trait_profile)
	# Nálada obou: v dobré náladě člověk víc snese, ve špatné vybuchne dřív (max ±MOOD_WEIGHT).
	p += clampf((mood.value + partner.mood.value) * 0.5 / 100.0, -1.0, 1.0) * MOOD_WEIGHT
	p += friendship / 300.0
	# Stres a vznětlivost zvyšují riziko hádky.
	p -= (maxf(mental.stress - TALK_STRESS_FREE, 0.0) + maxf(partner.mental.stress - TALK_STRESS_FREE, 0.0)) / TALK_STRESS_DIV
	p -= Traits.sum_param(trait_profile, "argue_bias") + Traits.sum_param(partner.trait_profile, "argue_bias")
	# Špatná nálada (naštvaný, unavený, napjatý) zvyšuje riziko konfliktu.
	for e in [mood.emotion, partner.mood.emotion]:
		p -= float(TALK_EMOTION_PENALTY.get(e, 0.0))
	if complaint != "":
		p -= COMPLAINT_PENALTY
	# Přímá a doslovná komunikace (neuro profil): obou stran, podle toho, jak blízcí si jsou.
	if not psy.is_neutral():
		p += psy.neuro.talk_bias(friendship, psy.k())
	var pp = partner.get("psy")
	if pp != null and not pp.is_neutral():
		p += pp.neuro.talk_bias(float(partner.relationships.get(sim_name, 0.0)), pp.k())
		p += pp.mood.talk_bias(float(partner.mental.stress), pp.k())
	if not psy.is_neutral():
		p += psy.mood.talk_bias(mental.stress, psy.k())
		p -= 0.1 * psy.subs.irritability(psy.sub_withdrawal, psy.sub_withdrawal_id)
	# Zrezivělé sociální dovednosti po dlouhé izolaci (obě strany; ≤ 0,08 a ≤ 0,04).
	if not psy.socdep.is_neutral():
		p -= psy.socdep.talk_penalty(psy.k())
	if pp != null and not pp.socdep.is_neutral():
		p -= 0.5 * pp.socdep.talk_penalty(pp.k())
	# Světonázor: shoda na tom, na čem jim záleží, je jen jeden z mnoha faktorů (±0,03).
	if pp != null and psy.worldview.active():
		p += psy.worldview.talk_bias(pp.worldview)
	# Sociální paměť obou: dobré zkušenosti spolu trochu pomáhají, křivdy trochu brzdí (±0,04 každý).
	p += psy.memory.talk_bias(memory_key(partner))
	if pp != null:
		p += pp.memory.talk_bias(memory_key(self))
	return clampf(p, 0.08, 0.92)


## Šance, že `listener` utne začínající hádku smířlivou odpovědí (podle jeho nálady).
static func deescalation_chance(listener: Node3D) -> float:
	return DEESCALATE_MAX * clampf((float(listener.mood.value) - DEESCALATE_FROM) / DEESCALATE_SPAN, 0.0, 1.0)


## Ve stresu nebo v depresi postava výtku někdy spolkne (nevyjde z toho hádka), ale není to
## zadarmo: vrací se v myšlenkách (ruminace) a krátce ji to drží v napětí.
func maybe_swallow(complaint: String, partner: Node3D) -> String:
	if complaint == "" or mental == null:
		return complaint
	var av: float = mental.avoidance(mental_cfg())
	if not psy.is_neutral():
		av *= psy.neuro.swallow_mult(psy.k())
	if av <= 0.0 or rng.randf() >= av * 0.6:
		return complaint
	swallowed_complaints += 1
	mental.dep.on_rumination(0.3)
	mood.add_moodlet("spolknuta_" + partner.name, gendered("Radši jsem mlčel(a)"), "napjaty", -3.0, 180.0)
	return ""


## Vybere (a spotřebuje) čerstvou stížnost na `partner`; prošlé zahodí. Vrací téma nebo "".
func take_complaint(partner: Node3D) -> String:
	var c = pending_complaints.get(partner.sim_name, null)
	pending_complaints.erase(partner.sim_name)
	if typeof(c) != TYPE_DICTIONARY:
		return ""
	if now() - float(c.get("t", -1.0e9)) > COMPLAINT_TTL:
		return ""
	return String(c.get("topic", ""))


## Stres z hádky podle aktuálního stresu a povahy (měkký strop – viz ARGUE_STRESS_CAP).
func argue_stress_amount() -> float:
	var cap := Traits.get_param(trait_profile, "argue_stress_cap", ARGUE_STRESS_CAP)
	var f := clampf((cap - mental.stress) / ARGUE_STRESS_RAMP, ARGUE_STRESS_MIN, 1.0)
	return ARGUE_STRESS * Traits.mult_param(trait_profile, "stress_gain") * f


## Zapíše do paměti změnu úrovně vztahu k `b` (cur → nv) podle SMĚRU i úrovně:
## zlepšení na přátelskou úroveň („je teď moje kamarádka“), zlepšení z nepřátelství („už není
## můj nepřítel“), ochlazení přátelství („už není moje nejlepší přítelkyně“) a zhoršení do
## nepřátelství („je teď můj nepřítel“). Beze změny úrovně nic.
func note_relationship_change(b: Node3D, cur: float, nv: float) -> void:
	var old_l := relationship_label(cur, b.grammar)
	var new_l := relationship_label(nv, b.grammar)
	if old_l == new_l or is_equal_approx(cur, nv):
		return
	var pron := Grammar.my(b.grammar)
	if nv > cur:
		if nv >= FRIEND_LEVEL:
			remember("%s je teď %s %s" % [b.sim_name, pron, new_l])
			add_joy_moodlet("novy_vztah_" + b.name, "Nové přátelství" if cur < FRIEND_LEVEL else "Sblížili jsme se",
				"stastny", 15.0, 360.0)
		else:
			remember("Vztah se zlepšil: %s už není %s %s" % [b.sim_name, pron, old_l])
	elif cur >= FRIEND_LEVEL:
		remember("Vztah se ochladil: %s už není %s %s" % [b.sim_name, pron, old_l])
	else:
		remember("Vztah se zhoršil: %s je teď %s %s" % [b.sim_name, pron, new_l])


## Svěření se: partner buď naslouchá, nebo odbyde (stigma). Výsledek ovlivní vztah i úlevu.
func _start_confide(partner: Node3D, act: Dictionary) -> void:
	var dismissed: bool = partner.dismisses_confide(self)
	_confide_dismissed = dismissed
	var partner_act: Dictionary = act.duplicate(true)
	partner_act.erase("coping")  # coping (úleva) patří jen tomu, kdo se svěřuje
	partner_act.erase("usable_in_panic")
	if dismissed:
		act["label"] = "Svěřuje se: " + partner.first_name()
		act["duration"] = 12.0
		partner_act["label"] = "Odbývá: " + first_name()
		partner_act["duration"] = 12.0
		partner_act["effects"] = {"social": 3.0}
		mood.add_moodlet("odbyti_" + String(partner.name), "Odbyl%s mě: %s" % [Grammar.past(partner.grammar), partner.first_name()],
			"smutny", -10.0, 360.0)
		var rc: float = float(relationships.get(partner.sim_name, 0.0))
		relationships[partner.sim_name] = clampf(rc - 4.0, -100.0, 100.0)
		note_relationship_change(partner, rc, float(relationships[partner.sim_name]))
		ledger.on_hurt_by(partner.sim_name, 8.0, now())
		ledger.record_trust(partner.sim_name, "dismissed", -9.0)
		remember_social(partner, "trust_breach", 0.6, "self", interpret_intent(0.5))
		psy.worldview.experience("optimism", -0.02)
		inner_trigger("grievance", partner, 0.35)
		remember("Svěřil(a) jsem se a %s to odbyl%s" % [partner.sim_name, Grammar.past(partner.grammar)])
		_social_positive = false
		_on_rejection_cue("dismissed", partner)
		# Naučené mlčení: příště se tomuhle člověku (a trochu i všem) svěřím hůř.
		if world != null and world.has_method("silence_on_brushed"):
			world.silence_on_brushed(self, partner, "")
	else:
		act["label"] = "Svěřuje se: " + partner.first_name()
		partner_act["label"] = "Naslouchá: " + first_name()
		add_joy_moodlet("vyslechl_" + String(partner.name), "Někdo mě vyslechl", "spokojeny", 10.0, 480.0)
		for pair in [[self, partner], [partner, self]]:
			var a: Node3D = pair[0]
			var b: Node3D = pair[1]
			var c0: float = float(a.relationships.get(b.sim_name, 0.0))
			a.relationships[b.sim_name] = clampf(c0 + 3.0, -100.0, 100.0)
			a.note_relationship_change(b, c0, float(a.relationships[b.sim_name]))
		ledger.record_trust(partner.sim_name, "support", 8.0)
		remember_social(partner, "support", 0.5)
		_share_memory_with(partner)
		psy.voice.resolve("", 0.25)
		_betrayal_support(0.5, partner)
		_trauma_support(0.5, partner)
		inner_positive("warm", partner)
		emotions.impulse("confided", partner.sim_name)
		partner.emotions.impulse("comforted_other", sim_name, 0.7)
		_learn_connection(partner)
		# Korektivní zkušenost: někdo vyslechl → naučené mlčení slábne (u toho, kdo dřív odbyl, i vůči němu).
		if world != null and world.has_method("silence_on_heard"):
			world.silence_on_heard(self, partner, "", 0.7)
		remember("Svěřil(a) jsem se – %s mě vyslechl%s" % [partner.sim_name, Grammar.past(partner.grammar)])
	_detail_dirty = true
	partner._detail_dirty = true
	partner.join_social(self, partner_act)
	partner.say(ActionLibrary.random_line("confide_dismiss" if dismissed else "confide_ok", partner.rng, true), self)
	partner._social_positive = not dismissed
	_social_positive = not dismissed
	current_action = act
	social_partner = partner
	_begin_acting()


## Omluva: přijetí / „uvidíme“ / odmítnutí podle křivdy, vztahu, povahy, stresu a upřímnosti
## (historie omluv a porušených omluv). Spam omluv oběť nepřeruší – jen ji otráví.
## Rozhovor o drbech: konfrontace zdroje (přizná / zapře / hádka) nebo popření před posluchačem.
## Výsledek a dopady počítá autorita (main.gossip_talk); tady jen repliky, popisky a průběh rozhovoru.
## Bez čeho mluvit (nikdo nic neví / podezření už vyřešené) druhého NEPŘERUŠÍ – jen krátce odpoví.
var last_gossip_talk := {}
## Svědci hádky, která vznikla z konfrontace kvůli drbům, si odnesou drb se sníženou závažností
## (tlumí spirálu „hádka o drbech → nové drby“; review Grok #430).
const GOSSIP_ESCALATION_WITNESS_SEV := 0.6
var _witness_sev_mult := 1.0


func _start_gossip_talk(partner: Node3D, act: Dictionary) -> void:
	var aid := String(act["id"])
	var ev: Dictionary = {}
	if world != null and world.has_method("gossip_talk"):
		ev = world.gossip_talk(self, partner, aid)
	last_gossip_talk = ev.duplicate()
	var outcome := String(ev.get("outcome", "nothing"))
	var confront := aid == "confront_gossip"
	say(ActionLibrary.random_line("confront_open" if confront else "deny_open", rng))
	_detail_dirty = true
	partner._detail_dirty = true
	if ev.is_empty() or outcome in ["nothing", "repeat"]:
		act["label"] = ("Vyčítá drby: " if confront else "Popírá drby: ") + partner.first_name()
		act["duration"] = 6.0
		act["effects"] = {}
		partner.say(ActionLibrary.random_line("deny_repeat" if outcome == "repeat" else "deny_nothing", partner.rng))
		current_action = act
		target = null
		_begin_acting()
		return
	var partner_act: Dictionary = act.duplicate(true)
	partner_act["effects"] = {"social": 2.0}
	if confront:
		act["label"] = "Vyříkává si drby s: " + partner.first_name()
		partner_act["label"] = "Čelí výčitkám kvůli drbům: " + first_name()
	else:
		act["label"] = "Popírá drby před: " + partner.first_name()
		partner_act["label"] = "Poslouchá, jak to bylo: " + first_name()
	partner.join_social(self, partner_act)
	var positive := outcome in ["admit", "believed"]
	if confront and outcome == "escalate":
		partner.say(ActionLibrary.random_line("confront_escalate", partner.rng))
		act["label"] = "Hádá se kvůli drbům s: " + partner.first_name()
		partner.current_action["label"] = "Hádá se kvůli drbům s: " + first_name()
		_witness_sev_mult = GOSSIP_ESCALATION_WITNESS_SEV
		_social_outcome(partner, -rng.randf_range(6.0, 12.0), "argue")
		_witness_sev_mult = 1.0
	else:
		var key := ("confront_" if confront else "deny_") + outcome
		if key == "deny_caught" and String(ev.get("kind", "")) == "panic":
			key = "deny_caught_gentle"
		partner.say(ActionLibrary.random_line(key, partner.rng))
	_social_positive = positive
	partner._social_positive = positive
	current_action = act
	social_partner = partner
	_begin_acting()


func _start_apology(partner: Node3D, act: Dictionary) -> void:
	var t := now()
	var cfg := mental_cfg()
	var rel_p: float = float(partner.relationships.get(sim_name, 0.0))
	# Sociální paměť oběti: dobré zkušenosti s omlouvajícím se odpuštění trochu usnadní, křivdy ztíží (±0,08).
	var mem_forgive: float = 0.08 * partner.psy.memory.bias(memory_key(self)) if partner.get("psy") != null else 0.0
	var ev: Dictionary = partner.ledger.evaluate_apology(sim_name, t, rel_p,
		Traits.sum_param(partner.trait_profile, "forgiveness") + mem_forgive, partner.mental.stress, partner.rng.randf())
	var outcome: String = ev["outcome"]
	if outcome in ["accepted", "partial", "rejected"]:
		emotions.impulse("apology_" + outcome, partner.sim_name)
		if outcome == "accepted":
			partner.emotions.impulse("apology_accepted", sim_name)
	last_apology = ev.duplicate()
	last_apology["target"] = partner.sim_name
	partner.ledger.receive_apology(sim_name, outcome, t)
	ledger.apology_given(partner.sim_name, outcome, t)
	# Omluva od toho, kdo odbyl, tlumí naučené mlčení vůči němu (přijatá víc, „uvidíme“ míň).
	if outcome in ["accepted", "partial"] and world != null and world.has_method("silence_on_apology"):
		world.silence_on_apology(partner, self, outcome)
	match outcome:
		"accepted":
			partner.remember_social(self, "apology", 0.6)
			# Řešení: omluva uvolní přemítání o tom člověku u obou.
			psy.voice.resolve(memory_key(partner), 0.5)
			partner.psy.voice.resolve(memory_key(self), 0.5)
			if partner.psy.betrayal.on_repair(memory_key(self), true, t):
				partner._detail_dirty = true
			inner_positive("relief", partner)
		"partial":
			partner.remember_social(self, "apology", 0.3)
			psy.voice.resolve(memory_key(partner), 0.25)
			partner.psy.betrayal.on_repair(memory_key(self), false, t)
		"rejected":
			remember_social(partner, "rejection", 0.5, "self", "none")
			inner_trigger("failure", partner, 0.4)
	var g := Grammar.past(grammar)
	var reply := ActionLibrary.random_line("apology_" + outcome, partner.rng, true).replace("(a)", g)
	say(ActionLibrary.random_line("apology", rng, true), partner)
	act["label"] = "Omlouvá se: " + partner.first_name()
	_detail_dirty = true
	partner._detail_dirty = true
	# Spam a omluva „za nic“ druhého NEPŘERUŠÍ (nejde tím zdržovat cizí postavu) – jen odpoví.
	if outcome == "spam" or outcome == "none":
		act["label"] = "Omlouvá se do prázdna" if outcome == "spam" else "Omlouvá se: " + partner.first_name()
		act["duration"] = 6.0
		act["effects"] = {}
		if outcome == "spam":
			partner.mood.add_moodlet("otravuje_" + String(name), "Otravuje s omluvami: " + first_name(), "nesvuj", -4.0, 120.0)
			partner.relationships[sim_name] = clampf(rel_p - 1.0, -100.0, 100.0)
		partner.say(reply, self)
		current_action = act
		target = null
		_begin_acting()
		return
	var partner_act: Dictionary = act.duplicate(true)
	partner_act["label"] = "Poslouchá omluvu: " + first_name()
	partner_act["effects"] = {"social": 4.0}
	match outcome:
		"accepted":
			for pair in [[self, partner], [partner, self]]:
				var a: Node3D = pair[0]
				var b: Node3D = pair[1]
				var cur: float = float(a.relationships.get(b.sim_name, 0.0))
				var nv := clampf(cur + 8.0, -100.0, 100.0)
				a.relationships[b.sim_name] = nv
				a.add_joy_moodlet("usmireni_" + String(b.name), "Usmířili jsme se: " + b.first_name(), "spokojeny", 10.0, 480.0)
				a.remember("Usmířil(a) jsem se – %s" % b.sim_name)
				a.note_relationship_change(b, cur, nv)
				a.social_event.emit(a, true, relationship_label(cur, b.grammar) != relationship_label(nv, b.grammar))
				a.mood.remove_moodlet("hadka_" + String(b.name))
				a.mood.remove_moodlet("urazka_" + String(b.name))
			mood.remove_moodlet("vycitky_" + String(partner.name))
		"partial":
			partner.relationships[sim_name] = clampf(rel_p + 2.0, -100.0, 100.0)
			mood.add_moodlet("omluva_zkusil_" + String(partner.name), gendered("Aspoň jsem to zkusil(a)"), "spokojeny", 3.0, 240.0)
		"rejected":
			mood.add_moodlet("odmitnuta_omluva_" + String(partner.name), "Odmítnutá omluva", "smutny", -8.0, 300.0)
			remember("%s odmítl%s moji omluvu" % [partner.sim_name, Grammar.past(partner.grammar)])
			mental.dep.on_event(0.01, cfg)
			mental.threat = clampf(mental.threat + vigilance.observe("rejection"), 0.0, 1.0)
			_on_rejection_cue("real", partner)
			if Traits.mult_param(trait_profile, "pride") < 0.8:
				# Pyšného odmítnutí naštve – „tak si trhni“.
				relationships[partner.sim_name] = clampf(float(relationships.get(partner.sim_name, 0.0)) - 3.0, -100.0, 100.0)
	partner.join_social(self, partner_act)
	partner.say(reply, self)
	var ok := outcome != "rejected"
	_social_positive = ok
	partner._social_positive = ok
	current_action = act
	social_partner = partner
	_begin_acting()


## kind: "chat" (příjemný hovor), "argue" (hádka), "insult" (urážka od self směrem k partnerovi).
func _social_outcome(partner: Node3D, delta: float, kind: String) -> void:
	var now: float = _clock.total_minutes
	var positive := kind == "chat"
	var cfg := mental_cfg()
	# Stres z konfliktu (vznětliví ho nabírají rychleji, ale s nižším stropem) a svědci hádky.
	if kind == "argue":
		mental.on_stressor("argue", argue_stress_amount(), cfg)
		partner.mental.on_stressor("argue", partner.argue_stress_amount(), cfg)
		mental.threat = clampf(mental.threat + vigilance.observe("argument", 0.75), 0.0, 1.0)
		partner.mental.threat = clampf(partner.mental.threat + partner.vigilance.observe("argument", 0.75), 0.0, 1.0)
		trauma_cue("shouting", 0.7, partner)
		partner.trauma_cue("shouting", 0.7, self)
	elif kind == "insult":
		mental.on_stressor("insult", 3.0 * Traits.mult_param(trait_profile, "stress_gain"), cfg)
		partner.mental.on_stressor("insulted", 16.0 * Traits.mult_param(partner.trait_profile, "stress_gain"), cfg)
		partner.mental.threat = clampf(partner.mental.threat + partner.vigilance.observe("insulted"), 0.0, 1.0)
		partner._on_rejection_cue("real", self)
		partner.trauma_cue("insult", 0.8, self)
	else:
		vigilance.observe("safe_social")
		partner.vigilance.observe("safe_social")
	if kind in ["argue", "insult"]:
		_witness_conflict(partner, cfg, kind)
	elif positive:
		_check_jealousy(partner, cfg)
	# Křivdy a vina: hádka zraní oba, urážka hlavně oběť (útočník cítí vinu, pokud se zrovna „neulevil“).
	if kind == "argue":
		ledger.on_hurt_by(partner.sim_name, 8.0, now)
		partner.ledger.on_hurt_by(sim_name, 8.0, now)
		ledger.on_hurt_other(partner.sim_name, 5.0)
		partner.ledger.on_hurt_other(sim_name, 5.0)
	elif kind == "insult":
		partner.ledger.on_hurt_by(sim_name, 25.0, now)
		var vented := 1.0 if mood.emotion == "nastvany" else Traits.weight(trait_profile, "brucoun")
		ledger.on_hurt_other(partner.sim_name, lerpf(20.0, 6.0, vented))
	for pair in [[self, partner], [partner, self]]:
		var a: Node3D = pair[0]
		var b: Node3D = pair[1]
		var cur: float = float(a.relationships.get(b.sim_name, 0.0))
		var d := delta
		# Klesající výnos: blízké vztahy rostou pomaleji, opakovaný hovor brzy po sobě skoro nic.
		if d > 0.0:
			d *= clampf(1.0 - cur / 110.0, 0.1, 1.0)
			# Nevyřešená křivda brzdí oteplování; příjemný hovor ji pomalu obrušuje.
			d *= a.ledger.warmth_mult(b.sim_name)
			if a.psy.worldview.active():
				d *= a.psy.worldview.warmth_mult(b.psy.worldview)
			a.ledger.soften(b.sim_name, 3.0)
		var since: float = now - float(a.last_talk.get(b.sim_name, -10000.0))
		if kind == "argue":
			d *= ARGUE_REL_MULT
		if since < REPEAT_TALK_WINDOW and kind != "insult":
			d *= REPEAT_TALK_MULT
		var nv := clampf(cur + d, -100.0, 100.0)
		a.relationships[b.sim_name] = nv
		a.last_talk[b.sim_name] = now
		a._detail_dirty = true
		var old_label := relationship_label(cur, b.grammar)
		var new_label := relationship_label(nv, b.grammar)
		a.social_event.emit(a, positive, new_label != old_label)
		if positive:
			a.ledger.record_trust(b.sim_name, "warm", 1.4)
			a._learn_connection(b)
			a.add_joy_moodlet("rozhovor_" + b.name, "Příjemný rozhovor", "stastny", 10.0, 150.0)
		elif kind == "awkward":
			a.ledger.record_trust(b.sim_name, "awkward", -0.2)
			a.mood.add_moodlet("trapne_ticho_" + b.name, "Rozhovor vyšuměl", "nesvuj", -2.0, 70.0)
		elif kind == "misunderstanding":
			a.ledger.record_trust(b.sim_name, "misunderstanding", -1.3)
			a.mood.add_moodlet("nedorozumeni_" + b.name, "Nerozuměli jsme si", "nesvuj", -4.0, 120.0)
		elif kind == "insult":
			if a == self:
				# Ten, kdo uráží: bručoun nebo naštvaný si uleví, ostatní mají výčitky.
				var relief := 1.0 if mood.emotion == "nastvany" else Traits.weight(trait_profile, "brucoun")
				if relief > 0.0:
					a.mood.add_moodlet("ulevil_" + b.name, "Ulevil(a) si".replace("(a)", Grammar.past(grammar)), "energicky", 5.0 * relief, 90.0)
				if relief < 1.0:
					a.mood.add_moodlet("vycitky_" + b.name, "Výčitky svědomí", "smutny", -8.0 * (1.0 - relief), 240.0)
				a.remember("Urazil(a) – %s" % b.sim_name)
			else:
				a.mood.add_moodlet("urazka_" + b.name, "Urážka od: " + b.first_name(), "nastvany", -18.0, 360.0)
				a.remember("%s mě urazil%s" % [b.sim_name, Grammar.past(b.grammar)])
		else:
			a.mood.add_moodlet("hadka_" + b.name, "Nepříjemná hádka", "nastvany", -14.0, 200.0)
			a.remember("Pohádal(a) se – %s" % b.sim_name)
		# Apply the outcome once to each participant; their existing moodlets and
		# anxiety are not overwritten. Mild awkwardness is not a full argument.
		var emotional_event := kind
		if kind == "insult":
			emotional_event = "insulted_other" if a == self else "insulted"
		a.emotions.impulse(emotional_event, b.sim_name)
		# Sociální paměť: fakt (druh události) + výklad úmyslu u záporných.
		match kind:
			"chat":
				a.remember_social(b, "pleasant_talk", 0.15)
				# Názor: v dobrém rozhovoru se posluchač pomalu posune k tomu, komu věří (téma mluvčího).
				if a.psy.worldview.active() and b.psy.worldview.active():
					var tp: String = b.psy.worldview.top_topic()
					if tp != "":
						a.psy.worldview.hear(b.psy.worldview, tp, a.ledger.trust_in(b.sim_name), true)
			"argue":
				a.remember_social(b, "grievance", 0.4, "self", a.interpret_intent(0.5))
				a.inner_trigger("grievance", b, 0.3)
			"awkward":
				a.remember_social(b, "misunderstanding", 0.15, "self", "unclear")
			"misunderstanding":
				a.remember_social(b, "misunderstanding", 0.3, "self", a.interpret_intent(0.7))
			"insult":
				if a != self:
					a.remember_social(b, "insult", 0.8, "self", "intended")
					a.inner_trigger("grievance", b, 0.5)
		# Social comparison is distinct from jealousy over losing a relationship.
		# Only a noticeably happier conversation partner while the observer is
		# already distressed may evoke a *small*, person-directed envy response.
		# It never creates a grievance or overrides ordinary positive contact.
		if positive and a.mood.value < -25.0 and a.emotions.level("sadness") > 35.0:
			var joy_gap: float = b.emotions.level("joy") - a.emotions.level("joy")
			if joy_gap > 25.0 and b.emotions.level("joy") > 55.0:
				a.emotions.impulse("envy", b.sim_name, clampf(joy_gap / 90.0, 0.2, 0.7))
		a.note_relationship_change(b, cur, nv)
	# Drby a pomluvy: po povedeném rozhovoru (jednou za rozhovor, jen na autoritě).
	if positive and world != null and world.has_method("gossip_exchange"):
		world.gossip_exchange(self, partner)


# ---------------------------------------------------------------- rozšíření psychiky (psyche_ext)

## Násobič chuti na akci z rozšíření psychiky (utility AI). Neutrální postava → přesně 1,0.
func psyche_action_weight(a: Dictionary) -> float:
	if psy == null or (psy.is_neutral() and psy.voice.loops.is_empty() and psy.voice.hopelessness <= 0.0 and not psy.eating.active() \
			and psy.betrayal.is_empty() and not psy.trauma.has_imprints() and psy.socdep.is_neutral()):
		return 1.0
	psy._mastery = mental.mastery
	psy._support = mental.support
	psy._now = now() if _clock != null else 0.0
	if psy.eating.food_anxiety > 0.0 and (a.get("tags", []) as Array).has("food"):
		return psy.action_weight(a, _clock.get_hour() if _clock != null else 12) \
			* psy.eating.food_weight(_others_near(4.0), float(needs.values["hunger"]))
	var sid := "alcohol" if String(a.get("id", "")) == "drink" else String(a.get("substance", ""))
	if sid != "" and not psy.subs.is_empty():
		var kk := _subs_k()
		if sid == "alcohol":
			return psy.action_weight(a, _clock.get_hour() if _clock != null else 12) * (1.0 + 3.0 * psy.subs.craving("alcohol") * kk)
		return psy.action_weight(a, _clock.get_hour() if _clock != null else 12) * psy.subs.use_weight(sid, now(), kk)
	return psy.action_weight(a, _clock.get_hour() if _clock != null else 12)


## Násobič výběru partnera pro sociální akci (maskování, později paměť a osobnostní akcenty).
func psyche_target_weight(other: Node3D, a: Dictionary) -> float:
	if psy == null or other == null:
		return 1.0
	psy._now = now() if _clock != null else 0.0
	return psy.target_weight(float(relationships.get(other.sim_name, 0.0)), a, memory_key(other))


## Klíč sociální paměti pro druhou postavu: stabilní uid z CharacterData (záložně jméno s předponou).
static func memory_key(other: Node3D) -> String:
	if other == null:
		return ""
	var u = other.get("char_uid")
	if typeof(u) == TYPE_STRING and String(u) != "":
		return String(u)
	return "n:" + String(other.get("sim_name"))


## Zapíše do sociální paměti událost od `other` (fakt + výklad). Nikdy nic neodesílá po síti.
func remember_social(other: Node3D, kind: String, severity: float, source := "self", interp := "none",
		place := "", whom: Node3D = null) -> void:
	if psy == null or other == null or _clock == null:
		return
	psy.memory.record(memory_key(other), String(other.sim_name), kind, severity, now(), source, interp, place,
		memory_key(whom) if whom != null else "")


## Výklad záporné události: jak jednoznačně postava čte úmysl (vigilance a citlivost na hrozbu).
func interpret_intent(ambiguity: float) -> String:
	if vigilance == null:
		return "unclear"
	var a: float = vigilance.appraisal("unclear_reply", ambiguity) + psy.accents.appraisal_shift()
	if a >= 0.55:
		return "intended"
	if a <= 0.3:
		return "accidental"
	return "unclear"


## Svěření: posluchač se dozví jen to, co mu postava sama řekne (nejsilnější křivdu na někoho třetího).
func _share_memory_with(listener: Node3D) -> void:
	if psy == null or listener == null or listener.get("psy") == null:
		return
	var tr: Dictionary = psy.memory.strongest_negative(memory_key(listener))
	if tr.is_empty() or float(tr["strength"]) < 0.15:
		return
	var who := String(tr["who"])
	listener.psy.memory.record(who, String(psy.memory.names.get(who, "?")), String(tr["kind"]),
		float(tr["severity"]) * 0.7, now(), "told", String(tr["interp"]), "", memory_key(self))


func _sim_by_name(n: String) -> Node3D:
	if world == null:
		return null
	for o in world.get_sims():
		if o != self and String(o.get("sim_name")) == n:
			return o
	return null


## Hodinová obnova popisků vztahu s hysterezí (soukromý HUD) – deterministicky, nezávisle na HUD.
func _update_memory_views() -> void:
	if world == null:
		return
	var vals := {}
	for o in world.get_sims():
		if o != self and relationships.has(o.sim_name):
			vals[memory_key(o)] = float(relationships[o.sim_name])
	psy.memory.update_views(vals)


## Smyslová zátěž (hluk z domácnosti, tlačenice): jen pro přetížení v neuro profilu.
func on_sensory_exposure(channel_name: String, amount: float) -> void:
	if psy == null or psy.is_neutral():
		return
	psy.neuro.on_sensory(channel_name, amount, psy.k())


## Krok rozšíření: režim obsahu (přepnutí za běhu), přetížení, sociální baterka, tiky.
func _psyche_tick(dm: float) -> void:
	var m := MentalState.cfg_mode(mental_cfg())
	if m != psy.mode:
		psy.set_mode(m)
		sensory.channel_gain = psy.neuro.channel_gains(psy.k())
		_apply_accents()
	# Sociální paměť vyhasíná u každého (hodinově); popisky vztahů s hysterezí jednou za herní hodinu.
	var hour_before := int((now() - dm) / 60.0)
	psy.memory.tick(dm)
	if psy.worldview.active():
		psy.worldview.tick(dm)
	if int(now() / 60.0) != hour_before:
		_update_memory_views()
	mental.dep.chronic_floor = psy.mood.chronic_floor(psy.k())
	_inner_tick(dm)
	if not psy.betrayal.is_empty():
		_betrayal_tick(dm)
	if not psy.trauma.is_empty():
		_trauma_tick(dm)
	_socdep_tick(dm)
	_eating_tick(dm)
	if psy.is_neutral():
		return
	if not psy.mood.is_empty():
		_mood_cycle_tick(dm)
	if not psy.ocd.is_empty():
		_ocd_tick(dm)
	if not psy.subs.is_empty():
		_substance_tick(dm)
	if not psy.psychosis.is_empty():
		_psychosis_tick(dm)
	var tags: Array = current_action.get("tags", []) if state == State.ACTING else []
	var res: Dictionary = psy.neuro.tick(dm, {"sleeping": _is_sleeping(), "social": social_partner != null,
		"quiet": tags.has("quiet") or tags.has("rest"), "stress": mental.stress}, psy.k(), psy.rng)
	var add := float(res.get("stress", 0.0))
	if add > 0.0:
		_psyche_stress("overload", add)
	if bool(res.get("tic", false)):
		_on_tic()


## Vnitřní hlas: zapíše myšlenku do soukromého proudu (stejná cesta jako rušivé myšlenky, respektuje
## nastavení „rušivé myšlenky“). Beznaděj sem NIKDY nejde (ta je jen v offline soukromém popisu).
func _push_thought(text: String, kind: String, other_grammar: String = "m") -> void:
	if text == "" or mental == null:
		return
	var cfg := mental_cfg()
	if float(cfg.get("thought_rate", 1.0)) <= 0.0:
		return
	var t := Grammar.form(text, grammar).replace("{ng}", Grammar.past(other_grammar))
	if not mental.thoughts.is_empty() and String(mental.thoughts[-1]["text"]) == t:
		return
	mental.thoughts.append({"t": now(), "text": t, "kind": kind})
	while mental.thoughts.size() > mental.MAX_THOUGHTS:
		mental.thoughts.pop_front()
	_detail_dirty = true


## Událost → smyčka myšlenek (vyhodnocení z dat: kdo, co, jak silně).
func inner_trigger(topic: String, other: Node3D, amount: float) -> void:
	if psy == null or _clock == null:
		return
	var nm := String(other.sim_name) if other != null else ""
	var txt: String = psy.voice.trigger(topic, memory_key(other) if other != null else "", nm,
		amount * psy.accents.rumination_mult(topic), now(), psy.k(), self_defectiveness_belief)
	_push_thought(txt, "inner_" + topic, String(other.grammar) if other != null else "m")


## Dobrá zkušenost → naděje / vděk / úleva (taky z dat, ne náhodná výplň).
func inner_positive(kind: String, other: Node3D) -> void:
	if psy == null or _clock == null:
		return
	var nm := String(other.sim_name) if other != null else ""
	var txt: String = psy.voice.positive(kind, memory_key(other) if other != null else "", nm, now(), psy.k())
	_push_thought(txt, "inner_" + kind, String(other.grammar) if other != null else "m")


## Brána autonomních akcí rozšíření (např. „vyhledat pomoc“): bez důvodu je AI nevolí, hráč může vždy.
func psyche_gate(kind: String) -> float:
	if psy == null:
		return 0.0
	match kind:
		"help":
			return maxf(maxf(maxf(maxf(psy.voice.help_need(), clampf(psy.subs.max_dependence() - 0.5, 0.0, 1.0) * _subs_k()),
				psy.eating.help_need()), psy.psychosis.help_need() * psy.k()),
				maxf(maxf(psy.betrayal.help_need(now()) * psy.k() if _clock != null else 0.0, psy.trauma.help_need() * psy.k()),
					psy.socdep.help_need(psy.k())))
		"ocd_ritual":
			return psy.ocd.gate("ritual") * psy.k()
		"ocd_resist":
			return psy.ocd.gate("resist") * psy.k()
		"cut_down":
			return clampf(psy.subs.max_dependence() - 0.35, 0.0, 1.0) * _subs_k()
	if kind.begins_with("substance:"):
		# (g) Sázení: když vsadit nejde (rejstřík, limit, prázdný rozpočet), AI ani HUD ho nenabízí.
		if kind == "substance:gambling" and world != null and world.has_method("gambling_active") and world.gambling_active() \
				and world.gambling_command_block(self, "gamble") != "":
			return 0.0
		return psy.subs.gate(kind.substr(10)) * _subs_k()
	return 0.0


func _inner_tick(dm: float) -> void:
	var kk: float = psy.k()
	var tags: Array = current_action.get("tags", []) if state == State.ACTING else []
	var distraction := 0.0
	if state == State.ACTING:
		if tags.has("fun") or tags.has("exercise") or tags.has("social") or tags.has("reading") or tags.has("cooking"):
			distraction = 0.8
		elif not tags.has("quiet") and not tags.has("rest") and not tags.has("sleep"):
			distraction = 0.3
	var night: bool = _clock.is_night() if _clock != null else false
	var sleeping := _is_sleeping()
	var v = psy.voice
	# Starost vzniká ze stavu (vysoký stres, vnímaná hrozba), jednou za herní hodinu, ne náhodně.
	if kk > 0.0 and int(now() / 60.0) != int((now() - dm) / 60.0) and not sleeping:
		var worry := maxf(mental.stress - 60.0, 0.0) / 80.0 + maxf(mental.threat - 0.35, 0.0) * 0.6
		if worry > 0.05:
			_push_thought(v.trigger("worry", "", "", worry * v.worry_k, now(), kk, 0.0), "inner_worry")
	var was_hopeless: float = v.hopelessness
	v.tick(dm, {"idle": state == State.IDLE, "quiet": tags.has("quiet") or tags.has("rest"),
		"night_awake": night and not sleeping, "sleeping": sleeping, "distraction": distraction,
		"stress": mental.stress, "burden": mental.dep.burden, "support": mental.support,
		"rejection": float(rejection.distress), "self_belief": self_defectiveness_belief,
		"allow_hopeless": _allows_rejection_risk()}, kk)
	if not v.loops.is_empty():
		mental.dep.on_rumination(v.rumination_feed() * dm / 60.0)
	# Krizová pomoc vlastníkovi: jen offline lokální HUD, nikdy po síti a nikdy jiným postavám.
	if v.hopelessness >= v.HOPELESS_SHOW and not v.crisis_shown:
		v.crisis_shown = true
		_detail_dirty = true
		if world != null and is_instance_valid(world) and world.get("net") != null and not world.net.is_networked() \
				and world.get("hud") != null and world.hud.has_method("show_notice"):
			world.hud.show_notice("Postava prožívá beznaděj. Pomáhá blízký člověk nebo odborná pomoc – "
				+ "Linka první psychické pomoci 116 123 (nonstop, zdarma), findahelpline.com.")
	if was_hopeless < v.HOPELESS_SHOW and v.hopelessness >= v.HOPELESS_SHOW:
		remember("Bylo mi hodně těžko")


# ---------------------------------------------------------------- trauma a spouštěče (TraumaMemory)

const PlacesScript := preload("res://scripts/world/places.gd")
## Místo, kde postava naposledy byla (pro spouštěč „place“ jen při VSTUPU, ne při setrvání). Neukládá se.
var _trauma_place := ""


## Klíč místa, kde postava právě je (Places): pevná zóna domu, postavená místnost nebo „away“ mimo parcelu.
func place_key() -> String:
	if bool(get("away")):
		return "away"
	if world != null and is_instance_valid(world) and world.has_method("place_key"):
		return String(world.place_key(global_position))
	return PlacesScript.zone_at(global_position, false)


## Chuť jít k objektu v bodě p podle míst spojených se stopou (planner – výběr objektu). Bez stop = 1.
func trauma_place_weight(p: Vector3) -> float:
	if psy == null or psy.trauma.imprints.is_empty():
		return 1.0
	var kk: float = psy.k()
	if kk <= 0.0 or psy.trauma.bound_places().is_empty():
		return 1.0
	return psy.trauma.place_weight(_place_of_point(p), kk)


## Klíč místa bodu s malou cache (audit Gemini 5. 12.: planner se ptá na každý objekt daného druhu a místo na
## zahradě stojí BFS parcely). Klíč cache = bod po 25 cm + revize parcely; po změně stavby se přepočítá.
var _place_cache := {}


func _place_of_point(p: Vector3) -> String:
	if world == null or not is_instance_valid(world) or not world.has_method("place_key"):
		return PlacesScript.zone_at(p, false)
	var lot = world.get("lot")
	var rev: int = int(lot.get("revision")) if lot != null and is_instance_valid(lot) and lot.get("revision") != null else 0
	var ck := "%d:%d:%d" % [roundi(p.x * 4.0), roundi(p.z * 4.0), rev]
	if _place_cache.has(ck):
		return String(_place_cache[ck])
	if _place_cache.size() >= 128:
		_place_cache.clear()
	var pk := String(world.place_key(p))
	_place_cache[ck] = pk
	return pk


## Spouštěč traumatu (křik, urážka, rána, dopis s dluhem, výtka, zrada, blízkost člověka…). Vlna napětí
## se projeví stresem, strachem a ostražitostí (napojí existující panické ataky); silná vlna přinese
## vtíravou vzpomínku bez podrobností. Jen na autoritě; bez otisků nebo s vypnutými tématy nic nedělá.
## Vrací reakci z TraumaMemory.on_cue (pro testy a volající jen ke čtení).
func trauma_cue(kind: String, intensity: float, who: Node3D = null, place: String = "") -> Dictionary:
	if psy == null or _clock == null or mental == null or not psy.trauma.has_imprints():
		return {}
	var kk: float = psy.k()
	if kk <= 0.0:
		return {}
	var w: Node3D = who if who != null and is_instance_valid(who) else null
	var safe: bool = mental.support >= 0.4 and mental.stress < 50.0
	var r: Dictionary = psy.trauma.on_cue(kind, intensity, memory_key(w) if w != null else "", now(), kk, safe, place)
	if r.is_empty():
		return r
	var s := float(r["strength"])
	mental.on_stressor("trauma_cue", (3.0 + 14.0 * s) * Traits.mult_param(trait_profile, "stress_gain"), mental_cfg())
	mental.threat = clampf(mental.threat + 0.2 * s, 0.0, 1.0)
	if emotions != null:
		emotions.shift("fear", 25.0 * s, String(w.sim_name) if w != null else "")
		emotions.shift("safety", -12.0 * s)
	if bool(r["flash"]):
		var tw := _sim_by_uid(String(r["who"])) if String(r["who"]) != "" else null
		_push_thought(psy.trauma.flash_text(String(r["id"]), String(r["who_name"]), now(),
			String(r.get("place_name", "")) if bool(r.get("place", false)) else ""), "inner_trauma",
			String(tw.grammar) if tw != null else "m")
		if s >= 0.7:
			say(["Promiň… potřebuju chvilku.", "Dej mi chvilku. Prosím.", "To nic, to přejde…"][absi(hash(str(int(now())) + sim_name)) % 3])
	_detail_dirty = true
	return r


## Silná zátěž ve hře může zanechat stopu (otisk), obvykle až opakovaně nebo ve velkém stresu.
## Vypnutá témata: nic nevzniká. Vrací "created" / "deepened" / "".
func trauma_acquire(id: String, sev: float, who: Node3D = null) -> String:
	if psy == null or _clock == null or mental == null or psy.k() <= 0.0:
		return ""
	var w: Node3D = who if who != null and is_instance_valid(who) else null
	var pk := place_key()
	_trauma_place = pk  # právě tu je – vstupem se to nepočítá (jinak by hned po události přišla druhá vlna)
	var res: String = psy.trauma.acquire(id, sev, memory_key(w) if w != null else "", String(w.sim_name) if w != null else "",
		clampf(mental.stress / 100.0, 0.0, 1.0), now(), pk)
	if res == "created":
		remember("Tohle (%s) se mě hluboko dotklo. Asi si to ponesu." % String(TraumaMemoryScript.EVENT_LABEL.get(id, "to, co se stalo")))
	if res != "":
		_detail_dirty = true
	return res


## Opora (svěření, deník, terapie): stopa se zpracovává; svěřit se člověku spojenému s otiskem se nepočítá.
func _trauma_support(strength: float, partner: Node3D) -> void:
	if psy == null or _clock == null or not psy.trauma.has_imprints():
		return
	if psy.trauma.on_support(strength, now(), memory_key(partner) if partner != null and is_instance_valid(partner) else ""):
		if psy.k() > 0.0 and strength >= 0.5:
			_push_thought(psy.trauma.grounding_thought(now()), "inner_relief")
		_detail_dirty = true


## Dechové cvičení: vlna napětí povolí (uzemnění).
func _trauma_grounding() -> void:
	if psy == null or _clock == null or not psy.trauma.has_imprints():
		return
	if psy.trauma.on_grounding(now()):
		if psy.k() > 0.0:
			_push_thought(psy.trauma.grounding_thought(now()), "inner_relief")
		_detail_dirty = true


## Vstup na místo spojené se stopou (spouštěč „place“): jen při změně místa a jen bdělé postavy na parcele.
## Bez stop s místem nic nepočítá (žádné dotazy na parcelu). Vypnutá témata: trauma_cue nic neudělá.
func _trauma_place_tick(tr) -> void:
	var bound: Array = tr.bound_places()
	if bound.is_empty():
		_trauma_place = ""
		return
	if _is_sleeping() or bool(get("away")):
		return
	var pk := place_key()
	if pk == _trauma_place:
		return
	_trauma_place = pk
	if bound.has(pk):
		trauma_cue("place", TraumaMemoryScript.PLACE_INTENSITY, null, pk)


## Krok traumatu: čas (citlivost, napětí, vyhýbání), hodinově špatné sny ve spánku, vtíravé vzpomínky
## v nečinnosti a v noci, blízkost člověka spojeného s otiskem a ticho v noci o samotě.
func _trauma_tick(dm: float) -> void:
	var tr = psy.trauma
	var t := now()
	tr.tick(t)
	_trauma_place_tick(tr)
	if int(t / 60.0) == int((t - dm) / 60.0) or not tr.has_imprints():
		return
	var kk: float = psy.k()
	if kk <= 0.0:
		return
	if _is_sleeping():
		if tr.nightmare(t, _clock.get_day(), kk):
			_detail_dirty = true
		return
	var night: bool = _clock.is_night()
	var tags: Array = current_action.get("tags", []) if state == State.ACTING else []
	var idle := state == State.IDLE or tags.has("quiet") or tags.has("rest")
	# Četnost vzpomínek řídí i nastavení „Rušivé myšlenky“ (vypnuto / jemně / normálně / silně; tlumený režim už v něm je).
	var kt := clampf(float(mental_cfg().get("thought_rate", 1.0)), 0.0, 1.6)
	var th: Dictionary = tr.intrusive_thought(t, idle or night, kt)
	if not th.is_empty():
		var tw := _sim_by_uid(String(th["who"])) if String(th["who"]) != "" else null
		_push_thought(String(th["text"]), "inner_trauma", String(tw.grammar) if tw != null else "m")
	if world == null:
		return
	for imp in tr.imprints.duplicate():
		if String(imp["who"]) == "":
			continue
		var o := _sim_by_uid(String(imp["who"]))
		if o != null and not bool(o.get("away")) and not o._is_sleeping() and o.global_position.distance_to(global_position) < 6.0:
			trauma_cue("person", 0.6, o)
	if night and _others_near(8.0) == 0 and tr.take_alone_night(_clock.get_day() if _clock.get_hour() >= 12 else _clock.get_day() - 1):
		trauma_cue("night_alone", 0.7, null)


# ---------------------------------------------------------------- následky zrady (BetrayalWound)

## Zrada odhalena: otevře (nebo rozdře) ránu a rozjede přemítání o křivdě. Vnitřní přesvědčení
## self_defectiveness se jen čte (stabilní soukromý posuvník, nikdy se nemění).
func _betrayal_open(cheater: Node3D, lover: Node3D, sev: float) -> void:
	if psy == null or _clock == null or cheater == null:
		return
	var lk := memory_key(lover) if lover != null and is_instance_valid(lover) else ""
	var ln := String(lover.sim_name) if lover != null and is_instance_valid(lover) else ""
	psy.betrayal.open(memory_key(cheater), String(cheater.sim_name), lk, ln, sev, now(), self_defectiveness_belief)
	inner_trigger("grievance", cheater, 0.45 + 0.35 * clampf(sev, 0.0, 1.0))
	_detail_dirty = true


## Opora (svěření, deník, terapie): rána se zpracovává. Svěřit se tomu, kdo zradil, zpracování nepočítá.
func _betrayal_support(strength: float, partner: Node3D) -> void:
	if psy == null or _clock == null or psy.betrayal.is_empty():
		return
	if psy.betrayal.on_support(strength, now(), memory_key(partner) if partner != null else ""):
		if psy.k() > 0.0 and strength >= 0.5:
			_push_thought(psy.betrayal.healing_thought(now()), "inner_relief")
		_detail_dirty = true


## Hypervigilance po zradě: podezření v (dalším) vztahu přibývá rychleji. Bez rány přesně 1,0.
func betrayal_suspicion_mult() -> float:
	if psy == null or psy.betrayal.is_empty():
		return 1.0
	return psy.betrayal.suspicion_mult(psy.k())


## Spouštěč zvenku (drb o nevěře toho, kdo zradil): rozdře ránu, nejvýš jednou za 6 h.
func betrayal_reminder(other: Node3D, amount: float) -> void:
	if psy == null or _clock == null or other == null or psy.betrayal.is_empty():
		return
	if psy.betrayal.on_reminder(memory_key(other), amount, now()):
		inner_trigger("grievance", other, 0.15)
		_detail_dirty = true


## Krok rány: časové hojení, rušivé otázky (hodinově, hlavně v nečinnosti a v noci) a spouštěče –
## vidět toho, kdo zradil, s milencem/milenkou, nebo milence samotného. Jen na autoritě (SimAgent).
func _betrayal_tick(dm: float) -> void:
	var b = psy.betrayal
	var t := now()
	b.tick(t)
	if b.is_empty():
		_detail_dirty = true
		return
	if int(t / 60.0) == int((t - dm) / 60.0) or _is_sleeping():
		return
	var kk: float = psy.k()
	var idle := state == State.IDLE or (state == State.ACTING and ((current_action.get("tags", []) as Array).has("quiet") \
		or (current_action.get("tags", []) as Array).has("rest")))
	var night: bool = _clock.is_night() if _clock != null else false
	var th: Dictionary = b.intrusive_thought(t, idle or night, kk)
	if not th.is_empty():
		var who := _sim_by_uid(String(th["about"]))
		_push_thought(String(th["text"]), "inner_betrayal", String(who.grammar) if who != null else "m")
		if bool(th["self_blame"]):
			inner_trigger("self_critical", null, 0.12)
		elif who != null:
			inner_trigger("grievance", who, 0.08)
	if world == null:
		return
	for w in b.wounds:
		var cheater := _sim_by_uid(String(w["about"]))
		var lover := _sim_by_uid(String(w["lover"])) if String(w["lover"]) != "" else null
		if cheater != null and lover != null and cheater.global_position.distance_to(global_position) < 12.0 \
				and lover.global_position.distance_to(cheater.global_position) < 3.0 and not cheater._is_sleeping():
			if b.on_reminder(String(w["about"]), 0.15, t) and kk > 0.0:
				mood.add_moodlet("bw_spolu_" + String(cheater.name), "Viděl%s je spolu" % Grammar.past(grammar), "nastvany", -6.0 * kk, 240.0)
				inner_trigger("grievance", cheater, 0.2)
				_detail_dirty = true
		elif lover != null and lover.global_position.distance_to(global_position) < 8.0:
			if b.on_reminder(String(w["lover"]), 0.06, t):
				_detail_dirty = true


func _sim_by_uid(uid: String) -> Node3D:
	if world == null or uid == "":
		return null
	for o in world.get_sims():
		if o != self and memory_key(o) == uid:
			return o
	return null


## Psychotické prožívání: spouštěče (spánek, extrémní stres, látky), průběh a zotavení; jen omezené
## násobiče a soukromé popisy, žádná vazba na násilí.
func _psychosis_tick(dm: float) -> void:
	var p = psy.psychosis
	var was: float = p.activity
	p.tick(dm, now(), {"sleeping": _is_sleeping(), "night": _clock.is_night() if _clock != null else false,
		"stress": mental.stress, "support": mental.support, "push": psy.subs.psychosis_push}, psy.k(), psy.rng)
	var th: float = p.threat_add()
	if th > 0.0:
		mental.threat = clampf(maxf(mental.threat, th), 0.0, 1.0)
		vigilance.alertness = clampf(maxf(float(vigilance.alertness), th), 0.0, 1.0)
	if was < 0.4 and p.activity >= 0.4:
		_detail_dirty = true
		remember("Svět mi připadal hodně zvláštní")


## Potíže s jídlem a tělem: vzniká jen z dat a jen při opt-in citlivém obsahu (sh_ed) + plných tématech.
func _eating_tick(dm: float) -> void:
	var allow := _allows_rejection_risk()
	if not allow and not psy.eating.active():
		return
	psy.eating.tick(dm, {"allow": allow, "self_belief": self_defectiveness_belief,
		"perfectionism": psy.accents.a("perfectionism"), "envy": emotions.level("envy"),
		"rejection": float(rejection.distress), "stress": mental.stress, "support": mental.support})


func _others_near(dist: float) -> int:
	var n := 0
	if world == null:
		return 0
	for o in world.get_sims():
		if o != self and o.has_method("command") and not o._is_sleeping() and o.global_position.distance_to(global_position) < dist:
			n += 1
	return n


## Návykové látky a činnosti: k = režim obsahu × povolená témata závislostí.
func _subs_k() -> float:
	return psy.k() if content_allowed("addiction") else 0.0


func _substance_tick(dm: float) -> void:
	var kk := _subs_k()
	var others := 0
	if world != null:
		for o in world.get_sims():
			if o != self and o.state == State.ACTING and String(o.current_action.get("substance", "")) != "" \
					and o.global_position.distance_to(global_position) < 6.0:
				others += 1
	var res: Dictionary = psy.subs.tick(dm, now(), {"stress": mental.stress, "sleeping": _is_sleeping(),
		"hour": _clock.get_hour() if _clock != null else 12, "others_using": others, "support": mental.support}, kk)
	_psyche_stress("withdrawal", float(res.get("stress", 0.0)))
	psy.sub_withdrawal = float(res.get("withdrawal", 0.0))
	psy.sub_withdrawal_id = String(res.get("withdrawal_id", ""))
	if float(res.get("crash", 0.0)) > 0.0:
		mood.add_moodlet("sub_dojezd", "Dojezd – prázdno a únava", "unaveny", -float(res["crash"]), 240.0)
		needs.add("energy", -float(res["crash"]))


## Užití látky / behaviorální epizoda (konec akce): prožitek s tolerancí, sledování návyku, obava blízkých.
func _substance_after_finish(id: String, interrupted: bool) -> void:
	var kk := _subs_k()
	var sid := String(current_action.get("substance", ""))
	if id == "drink":
		sid = "alcohol"
	if id == "cut_down" and not interrupted:
		psy.subs.cut_until = now() + 3.0 * 1440.0
		mental.mastery = clampf(mental.mastery + 0.01, 0.0, 1.0)
		remember("Rozhodl(a) jsem se to omezit")
		inner_positive("hope", null)
		return
	if sid == "" or interrupted or kk <= 0.0:
		return
	var res: Dictionary = psy.subs.on_use(sid, now(), kk)
	_psyche_stress("substance_relief", float(res.get("stress", 0.0)))
	if sid == "alcohol" and not psy.betrayal.is_empty() and psy.k() > 0.0:
		psy.betrayal.on_numb(now())  # otupí na pár hodin, pak se bolest vrátí silnější
	var liking := float(res.get("liking", 0.0))
	if liking >= 1.0:
		mood.add_moodlet("sub_" + sid, "Na chvíli úleva", "spokojeny", liking, 90.0)
	# Blízcí, kteří to vidí opakovaně, mají obavu (žádné odsuzování, žádná akce navíc).
	var concern := float(psy.subs.DEFS[sid]["concern"])
	if concern > 0.0 and world != null and (psy.subs.uses_today(sid, now()) >= 2 or psy.subs.dependence(sid) > 0.4):
		for o in world.get_sims():
			if o == self or not o.has_method("command") or o._is_sleeping() or o.global_position.distance_to(global_position) > 8.0:
				continue
			if sid == "alcohol" and world.has_method("gossip_observe"):
				world.gossip_observe(o, self, "drinking")
			if float(o.relationships.get(sim_name, 0.0)) >= 25.0:
				o.mood.add_moodlet("sub_obava_" + String(name), "Bojím se o: " + first_name(), "uzkostny", -4.0 * concern, 240.0)


## OCD smyčka: spouštěče z dat (dokončená akce, večer), nevyřešená obsese stojí stres.
func _ocd_tick(dm: float) -> void:
	var kk: float = psy.k()
	var o = psy.ocd
	var tags: Array = current_action.get("tags", []) if state == State.ACTING else []
	var busy := 0.8 if (tags.has("fun") or tags.has("social") or tags.has("exercise") or tags.has("reading")) else 0.0
	var add: float = o.tick(dm, {"sleeping": _is_sleeping(), "distraction": busy, "stress": mental.stress,
		"threat": mental.threat}, kk)
	if add > 0.0:
		_psyche_stress("ocd", add)
	if _clock != null and not _is_sleeping():
		var th: String = o.evening(_clock.get_day(), _clock.get_hour(), kk, psy.rng)
		_push_thought(th, "inner_ocd")


## Po dokončené akci: OCD spouštěč podle tématu, rituál (úleva + posílení) a odolání (napětí + oslabení).
func _ocd_after_finish(id: String, interrupted: bool) -> void:
	var kk: float = psy.k()
	var o = psy.ocd
	if id == "compulsion" and not interrupted:
		_psyche_stress("ocd_ritual", o.on_ritual(now(), kk))
		if o.rituals_today(now()) >= 4 and world != null:
			for x in world.get_sims():
				if x != self and x.has_method("command") and x.global_position.distance_to(global_position) < 5.0 and not x._is_sleeping():
					mood.add_moodlet("ocd_stud", "Stydím se, že to dělám znovu", "nesvuj", -4.0 * kk, 120.0)
					break
		return
	if id == "resist_urge":
		if not interrupted:
			_psyche_stress("ocd_resist", o.on_resist(kk))
			mental.mastery = clampf(mental.mastery + 0.01 * kk, 0.0, 1.0)
			mood.add_moodlet("ocd_odolal", gendered("Odolal(a) jsem nutkání"), "spokojeny", 4.0 * kk, 180.0)
			inner_positive("hope", null)
		return
	if interrupted:
		return
	var amt: float = o.trigger_for_action(id, current_action.get("tags", []))
	if amt > 0.0:
		_push_thought(o.trigger(amt, kk, psy.rng), "inner_ocd")


## Sociální úzkost: napětí PŘED setkáním s méně blízkým člověkem (expozice: když to dopadne dobře,
## existující učení zvládnutí snižuje citlivost); po rozhovoru krátké přehrávání.
func _social_anxiety_before(partner: Node3D) -> void:
	var sev: float = psy.social_anxiety * psy.k()
	if sev <= 0.0 or partner == null:
		return
	var closeness := clampf(float(relationships.get(partner.sim_name, 0.0)) / 60.0, 0.0, 1.0)
	mental.arousal = clampf(mental.arousal + 22.0 * sev * (1.0 - closeness), 0.0, 100.0)
	mental.threat = clampf(mental.threat + 0.15 * sev * (1.0 - closeness), 0.0, 1.0)


## Osobnostní akcenty: váhy acc_* do profilu rysů (existující parametry chemie, zášti, pýchy …) a háčky
## do emocí, důvěry a náročnosti sociálních akcí. Bez akcentů zůstává profil přesně původní.
func _apply_accents() -> void:
	var acc: Dictionary = psy.accents.profile_weights()
	if acc.is_empty():
		if typeof(trait_profile) == typeof(_base_trait_profile) and trait_profile == _base_trait_profile:
			emotions.amplitude = 1.0
			ledger.trust_gain_mult = 1.0
			mental.accent_social_cost = 0.0
			return
		trait_profile = _base_trait_profile
	else:
		var prof := {}
		if typeof(_base_trait_profile) == TYPE_DICTIONARY:
			prof = (_base_trait_profile as Dictionary).duplicate()
		else:
			for t in _base_trait_profile:
				prof[String(t)] = 1.0
		for key in acc:
			prof[key] = acc[key]
		trait_profile = prof
	mental.trait_vuln = Traits.sum_param(trait_profile, "vulnerability")
	mental.trait_dep = Traits.sum_param(trait_profile, "dep_vuln")
	for kk in needs.decay_mult:
		needs.decay_mult[kk] = 1.0
	Traits.apply_decay(trait_profile, needs)
	emotions.amplitude = psy.accents.emotion_amplitude()
	ledger.trust_gain_mult = psy.accents.trust_gain_mult()
	mental.accent_social_cost = psy.accents.social_cost()


## Průběh nálady: epizody, spánkový dluh, vazba depresivní fáze na existující depresivní zátěž.
func _mood_cycle_tick(dm: float) -> void:
	var kk: float = psy.k()
	var was: String = psy.mood.phase
	psy.mood.tick(dm, {"sleeping": _is_sleeping(), "night": _clock.is_night() if _clock != null else false,
		"stress": mental.stress, "support": mental.support, "push": psy.subs.elevation_push()}, kk, psy.rng)
	var d: float = psy.mood.depressive()
	if d > 0.0 and kk > 0.0:
		# Depresivní fáze tlačí zátěž k (nebo přes) práh epizody – stávající deprese pak nese stažení i zotavení.
		var tgt := 0.45 + 0.4 * d
		if mental.dep.burden < tgt:
			mental.dep.burden = minf(mental.dep.burden + (tgt - mental.dep.burden) * (1.0 - exp(-dm / 720.0)), mental.dep._cap(mental_cfg()))
	var e: float = psy.mood.elevation()
	if e > 0.0:
		mental.dep.burden = maxf(mental.dep.burden - 0.00004 * e * dm, 0.0)
	if was != psy.mood.phase:
		_detail_dirty = true
		if psy.mood.phase in ["hypomanic", "manic"]:
			remember("Mám v sobě nějak moc energie")


## Stres z rozšíření psychiky (s měkkým stropem MentalState a zápisem zdroje). Záporné = úleva.
func _psyche_stress(kind: String, amount: float) -> void:
	if amount == 0.0 or not is_finite(amount):
		return
	var before: float = mental.stress
	mental.stress = clampf(mental.stress + amount * (mental.stress_gain_factor() if amount > 0.0 else 1.0), 0.0, 100.0)
	if mental.stress > before:
		mental.stress_sources[kind] = float(mental.stress_sources.get(kind, 0.0)) + mental.stress - before


## Tik: neškodný a mimovolný. Postava ho nijak „nepoužívá“; před lidmi ji může krátce zahanbit.
func _on_tic() -> void:
	if world == null:
		return
	for o in world.get_sims():
		if o != self and o.has_method("command") and not o._is_sleeping() \
				and o.global_position.distance_to(global_position) < 4.0:
			mood.add_moodlet("nd_tik", "Tik zrovna před ostatními", "nesvuj", -3.0 * psy.k(), 90.0)
			return


## Narušený plán (obsazeno, vyrušení) – víc vadí tomu, kdo silně potřebuje předvídatelnost.
func _routine_disrupted() -> void:
	if psy == null or psy.is_neutral():
		return
	var r: float = psy.neuro.routine_need()
	if r <= 0.0:
		return
	_psyche_stress("routine", 3.0 * psy.k() * r)
	if r > 0.4:
		mood.add_moodlet("nd_rutina", "Narušený plán mě rozhodil", "napjaty", -4.0 * r * psy.k(), 90.0)


## Po dokončení / přerušení akce: sociální baterka a maskování, zájem, pracovní paměť, čas.
func _psyche_after_finish(_id: String, interrupted: bool, cop: String) -> void:
	if psy == null or psy.is_neutral():
		return
	var kk: float = psy.k()
	if kk <= 0.0:
		return
	var tags: Array = current_action.get("tags", [])
	var n = psy.neuro
	if not interrupted and social_partner != null and is_instance_valid(social_partner) and tags.has("social"):
		var res: Dictionary = n.on_social_finished(float(relationships.get(social_partner.sim_name, 0.0)), kk)
		if float(res["energy"]) < 0.0:
			needs.add("energy", float(res["energy"]))
		_psyche_stress("masking", float(res["stress"]))
	if not interrupted and n.is_interest(current_action):
		_psyche_stress("interest", n.on_interest_finished(now(), kk))
	if not interrupted and cop == "journal" and n.a("working_memory") > 0.0:
		# Silná stránka vnějších pomůcek: sepsat si věci uleví přetížené pracovní paměti víc.
		_psyche_stress("journal", -3.0 * kk * n.a("working_memory"))
	if not interrupted and tags.has("cooking") and n.a("working_memory") > 0.0 \
			and psy.rng.randf() < 0.15 * kk * n.a("working_memory"):
		mood.add_moodlet("nd_zapomnel", gendered("Zase jsem na něco zapomněl(a)"), "nesvuj", -4.0 * kk, 120.0)
	if bool(current_action.get("psy_extended", false)) and float(needs.values[needs.lowest()]) < 30.0:
		mood.add_moodlet("nd_cas", gendered("Zase jsem se zapomněl(a) v čase"), "nesvuj", -3.0 * kk, 120.0)


# ---------------------------------------------------------------- sociální deprivace (8. 12. 2026)

## Druh kontaktu pro SocialDeprivation podle dokončené sociální akce. "" = žádný kontakt (urážka, nátlak).
## Nepovedený rozhovor je jen povrchní kontakt; kvalitní je jen ten, který dopadl dobře.
static func socdep_kind(act: Dictionary, positive: bool) -> String:
	var tags: Array = act.get("tags", [])
	if not tags.has("social") or tags.has("mean") or tags.has("pressure"):
		return ""
	if not positive:
		return "talk_bad"
	var id := String(act.get("id", ""))
	if id == "chat":
		return "talk"
	if tags.has("intimacy"):
		return "intimacy"
	if tags.has("romance"):
		return "romance"
	if tags.has("repair"):
		return "repair"
	if tags.has("support"):
		return "support"
	if tags.has("conflict"):
		return "talk_bad"
	return "talk"


## Kontakt s lidmi → SocialDeprivation. Po dlouhé izolaci může být první kontakt nejistý (krátký moodlet),
## ale počítá se a pomáhá; ze stupně ≥ 2 navíc „bylo to těžké, ale dobře mi to udělalo“ (1× za den).
func socdep_contact(kind: String, _other: Node3D = null, q: float = 1.0) -> void:
	if psy == null or _clock == null or mental == null:
		return
	var was_neutral: bool = psy.socdep.is_neutral()
	var r: Dictionary = psy.socdep.on_contact(kind, q, now(), mental.mastery)
	var kk: float = psy.k()
	if kk > 0.0:
		if bool(r.get("awkward", false)):
			mood.add_moodlet("sd_nejiste", gendered("Odvykl(a) jsem lidem – bylo to nejisté"), "nesvuj", -2.0 * kk, 240.0)
		if bool(r.get("relief", false)):
			add_joy_moodlet("sd_ulevilo", "Bylo to těžké, ale dobře mi to udělalo", "spokojeny", 5.0 * kk, 720.0)
	if not was_neutral or bool(r.get("awkward", false)) or bool(r.get("relief", false)):
		_detail_dirty = true


## Terapie (TherapyHooks): sezení a domácí úkol zmenší zrezivění a stažení; samotné sezení je i kontakt.
func socdep_therapy(e: float, focus: bool) -> void:
	if psy == null:
		return
	psy.socdep.on_therapy(e, focus)
	_socdep_apply()
	_detail_dirty = true


## Přenese dopady stupně do MentalState (náročnost sociálních akcí, zranitelnost depresí). Volá se každý krok
## i po načtení hry (stav deprivace se ukládá, odvozené hodnoty ne).
func _socdep_apply() -> void:
	if psy == null or mental == null:
		return
	var kk: float = psy.k()
	mental.isolation_social_cost = psy.socdep.social_cost(kk)
	mental.isolation_dep_vuln = psy.socdep.dep_vuln(kk)


## Krok: zásobník kontaktu vyprchává, zátěž samoty roste/klesá, stupně s hysterezí. Hodinově okolnosti
## (potřeba lidí z rysů, zranitelnost, studená válka, zamčené dveře, celý den sám v šeru) a povrchní
## kontakt z přítomnosti lidí kolem (ne za zamčenými dveřmi, ne ve spánku). Žádné RNG.
func _socdep_tick(dm: float) -> void:
	var sd = psy.socdep
	var t := now()
	var kk: float = psy.k()
	var sleeping := _is_sleeping()
	if int(t / 60.0) != int((t - dm) / 60.0):
		var cfg := mental_cfg()
		var need_k := clampf(float(needs.decay_mult.get("social", 1.0)), 0.4, 1.8)
		var m := 1.0
		var locked := false
		var d = world.get("dynamics") if world != null and is_instance_valid(world) else null
		var pv = d.get("privacy") if d != null else null
		if pv != null and pv.has_method("has_lock"):
			locked = bool(pv.has_lock(String(name)))
		if locked:
			m *= 1.1
		var cw = _cold_war()
		if cw != null and world != null:
			for o in world.get_sims():
				if o != self and o.has_method("command") and int(cw.stage(sim_name, String(o.sim_name))) >= 2:
					m *= 1.15
					break
		var near := 0 if (sleeping or locked or away) else _others_near(6.0)
		if mood.has_moodlet("bez_svetla") and near == 0:
			m *= 1.1
		sd.set_context(need_k, mental.vulnerability(cfg), m)
		if near > 0:
			sd.on_contact("presence", 1.0, t)
		if not sleeping and social_partner == null:
			var th: String = sd.thought(t, kk)
			if th != "":
				_push_thought(th, "inner_isolation")
	var work := away and state == State.ACTING and bool(current_action.get("career", false))
	var ch: int = sd.tick(dm, {"k": kk, "sleeping": sleeping, "work": work, "support": mental.support})
	_socdep_apply()
	if ch != 0:
		_detail_dirty = true


## Soukromé slovní řádky pro vlastníka (offline HUD). Žádná čísla ani diagnózy.
func psyche_private_lines() -> PackedStringArray:
	if psy == null:
		return PackedStringArray()
	var out: PackedStringArray = psy.neuro.private_lines(psy.k())
	out.append_array(psy.mood.private_lines(psy.k()))
	var gs := get_node_or_null("/root/GameSettings") if is_inside_tree() else null
	out.append_array(psy.voice.private_lines(psy.k(), gs.CRISIS_LINES if gs != null else []))
	out.append_array(psy.accents.private_lines())
	out.append_array(psy.ocd.private_lines(psy.k()))
	if psy.eating.active():
		out.append_array(psy.eating.private_lines(gs.CRISIS_LINES if gs != null else []))
	out.append_array(psy.psychosis.private_lines(psy.k()))
	out.append_array(psy.worldview.private_lines())
	if _clock != null:
		out.append_array(psy.subs.private_lines(now(), _subs_k()))
		out.append_array(psy.betrayal.private_lines(psy.k(), now()))
		out.append_array(psy.trauma.private_lines(psy.k(), now()))
	if world != null and world.has_method("gossip_private_lines"):
		out.append_array(world.gossip_private_lines(self))
	return out


## Obnova z uložené hry (GameSave). Nevalidní data se ignorují (validace proběhla předem).
func restore_psyche(d: Variant) -> void:
	if psy.from_dict(d):
		sensory.channel_gain = psy.neuro.channel_gains(psy.k())
	_socdep_apply()


## Chance of a perceived rejection after an objectively good conversation.
## Uses threat interpretation rather than the emotional reactivity slider; no
## forced misinterpretation, deterministic under the character RNG seed.
func perceived_rejection_chance() -> float:
	var appraisal := vigilance.appraisal("unclear_reply", 0.7)
	var base := clampf((appraisal - 0.34) * 0.30 + maxf(mental.aversive_arousal() - 50.0, 0.0) / 900.0, 0.0, 0.22)
	return clampf(base + psy.accents.perceived_rejection_add() + psy.socdep.perceived_add(psy.k()), 0.0, 0.3)


## Risk theme is opt-in and full mental-health presentation only.
## Never include risk flags in public snapshot, multiplayer net_detail or AI action lists.
func _allows_rejection_risk() -> bool:
	if not is_inside_tree():
		return false
	var gs = get_node_or_null("/root/GameSettings")
	return gs != null and gs.mental_health_mode() == "full" and gs.allows_content("sh_ed")


## Separate appraisal (expectation) from emotional impact (rejection_reactivity).
## kind: perceived (an ambiguous social cue), dismissed (not heard), real (direct rejection).
## No injury, no scripted diagnosis and no forced player action can originate here.
func _on_rejection_cue(kind: String, other: Node3D, ambiguity := 0.0) -> Dictionary:
	if not content_allowed("mental_health") or other == null or mental == null:
		return {}
	var rel := float(relationships.get(other.sim_name, 0.0))
	var bond: Dictionary = ledger.attachment_to(other.sim_name, rel)
	var importance: float = float(bond["impact"])
	var appraisal := vigilance.appraisal("unclear_reply" if kind == "perceived" else "rejection", ambiguity)
	if kind == "perceived":
		mental.threat = clampf(mental.threat + vigilance.observe("unclear_reply", 0.5, ambiguity), 0.0, 1.0)
	var regulation: float = mental.regulation(float(needs.values["energy"]), float(needs.values["hunger"]))
	var response := rejection.on_cue(kind, importance, appraisal, mental.support, regulation)
	var rm: float = psy.accents.rejection_mult() * psy.socdep.rejection_mult(psy.k())
	# Odmítnutí (i domnělé) samotu prohlubuje; po dlouhé izolaci bolí víc (rejection_mult 1..1,45).
	psy.socdep.on_rejection(0.5 if kind == "perceived" else 1.0, psy.k())
	var gain: float = float(response.get("stress", 0.0)) * mental.stress_gain_factor() * rm
	mental.stress = clampf(mental.stress + gain, 0.0, 100.0)
	mental.arousal = clampf(mental.arousal + float(response.get("arousal", 0.0)), 0.0, 100.0)
	if gain > 0.0:
		mental.stress_sources["rejection"] = float(mental.stress_sources.get("rejection", 0.0)) + gain
	# Perceived rejection describes an interpretation, not what the other intended.
	emotions.impulse("rejection_perceived" if kind == "perceived" else (
		"dismissed" if kind == "dismissed" else "rejection_real"), other.sim_name,
		(0.35 + clampf(float(response.get("distress_added", 0.0)) * 3.0, 0.0, 1.0)) * rm)
	# Grandiozita: odmítnutí se mění spíš ve vztek než ve smutek (jen posun emocí, žádná akce).
	if psy.accents.a("grandiosity") > 0.0:
		emotions.shift("anger", 10.0 * psy.accents.a("grandiosity"), other.sim_name)
	var added := float(response.get("distress_added", 0.0))
	if added > 0.01:
		var label := "Obavy z odmítnutí" if kind == "perceived" else "Zasáhlo ji odmítnutí"
		# Gender-neutral Czech caption for both protagonist and NPC; avoid labelling a guess as fact.
		if kind != "perceived":
			label = "Bolestivé odmítnutí"
		mood.add_moodlet("pocit_odmitnuti_" + other.sim_name, label, "smutny",
			-maxf(1.0, added * 25.0), 180.0)
		_detail_dirty = true
	rejection.update_concern(mental.stress, regulation, mental.support, _allows_rejection_risk())
	return response


## Privately usable by the owning player's editor / future safety-aware support presentation.
## No numbers, methods or instructions concerning self-harm are exposed.
func private_rejection_status() -> Dictionary:
	var status: Dictionary = rejection.private_status(_allows_rejection_risk())
	# Severe ongoing emotional strain merits care in its own right; this is
	# neither a SH probability nor a diagnosis. Visible only on offline HUD.
	if content_allowed("mental_health") and mental != null and 			mental.dep.burden >= 0.85 and mental.stress >= 70.0:
		status["support_needed"] = true
		status["state"] = "výrazná psychická zátěž"
	return status


## Writer/editor API: the bond is directional and stored in the existing private ledger.
## It does not alter the public liking score and creates no guaranteed rejection outcome.
## Learn how strongly a specific real person matters; affection, trust and
## dependency remain distinct. Multiple safe bonds reduce overconcentration.
func _learn_connection(other: Node3D) -> void:
	if ledger == null or other == null:
		return
	var reliable_alternatives := 0
	for who in relationships:
		if who != other.sim_name and float(relationships[who]) >= 25.0 and ledger.trust_in(String(who)) > 55.0:
			reliable_alternatives += 1
	ledger.learn_attachment(other.sim_name,
		float(relationships.get(other.sim_name, 0.0)),
		Traits.weight(trait_profile, "spolecensky"),
		clampf(float(rejection.reactivity) * psy.accents.attachment_mult(), 0.0, 1.0), reliable_alternatives)


func set_attachment_to(who: String, importance: float, dependency: float) -> bool:
	if ledger == null or not ledger.set_attachment(who, importance, dependency):
		return false
	_detail_dirty = true
	return true


## Explicit private API for owner-only/offline relationship display.
func private_attachment_labels() -> Dictionary:
	var out := {}
	for n in relationships:
		var note: String = String(ledger.attachment_label(String(n), float(relationships[n])))
		var other: Node3D = _sim_by_name(String(n))
		if other != null:
			var view: String = psy.memory.current_view(memory_key(other))
			if view != "":
				note += " · " + view
			var lines: PackedStringArray = psy.memory.describe(memory_key(other), Callable(self, "gendered"), 1)
			if not lines.is_empty():
				note += " · pamatuje si: " + lines[0]
		var trusted: float = ledger.trust_in(String(n))
		if trusted >= 75.0:
			note += " · důvěra"
		elif trusted <= 25.0:
			note += " · nedůvěra"
		out[n] = note
	return out


## Presentation-only hook for a completed, strictly offscreen, non-playable event.
## Does NOT perform harm and is never an AI/player action or generated by a risk threshold.
## Full adult-sensitive opt-in, local offline world + active HUD required: no network leak.
func present_implied_sensitive_incident(kind: String = "self_harm") -> bool:
	if kind != "self_harm" or not _allows_rejection_risk():
		return false
	if world == null or not is_instance_valid(world) or world.get("net") == null:
		return false
	if world.net.is_networked() or world.get("hud") == null or visual == null:
		return false
	if _privacy_mask != null and is_instance_valid(_privacy_mask):
		return false
	_privacy_mask = SensitivePrivacyMask.new()
	_privacy_mask.name = "SensitiveEventOccluder"
	add_child(_privacy_mask)
	if not _privacy_mask.begin(visual):
		_privacy_mask.queue_free()
		_privacy_mask = null
		return false
	_privacy_mask.completed.connect(_after_sensitive_incident)
	return true


func _after_sensitive_incident() -> void:
	if _privacy_mask != null and is_instance_valid(_privacy_mask):
		_privacy_mask.queue_free()
		_privacy_mask = null
	var gs = get_node_or_null("/root/GameSettings")
	if gs == null or gs.mental_health_mode() != "full" or not gs.allows_content("sh_ed"):
		return
	var note := "Došlo k epizodě sebepoškozování. Postava může potřebovat podporu."
	# HUD is local/offline ONLY. No network RPC, no status or event replicated.
	if world != null and is_instance_valid(world) and world.get("hud") != null:
		world.hud.show_notice(note)
	private_sensitive_event_notice.emit(note)


## Kdo stojí poblíž hádky, toho to taky rozhodí (úzkostné víc).
func _witness_conflict(partner: Node3D, cfg: Dictionary, kind := "argue") -> void:
	if world == null:
		return
	for o in world.get_sims():
		if o == self or o == partner or not o.has_method("command") or o._is_sleeping():
			continue
		if o.global_position.distance_to(global_position) < WITNESS_DIST * 0.7:
			o.mental.on_stressor("witness_conflict", 3.0, cfg)
			o.trauma_cue("shouting", 0.3 if kind == "insult" else 0.45, self)
			# Svědek ví jen to, co viděl: hádku obou, nebo kdo koho urazil.
			if kind == "insult":
				o.remember_social(self, "conflict_seen", 0.5, "witnessed", "none", "", partner)
			else:
				o.remember_social(self, "conflict_seen", 0.3, "witnessed", "none", "", partner)
				o.remember_social(partner, "conflict_seen", 0.3, "witnessed", "none", "", self)
			# Svědek má o čem mluvit (drby).
			if world.has_method("gossip_observe"):
				if kind == "insult":
					world.gossip_observe(o, self, "insult", _witness_sev_mult, partner)
				else:
					world.gossip_observe(o, self, "fight", _witness_sev_mult, partner)
					world.gossip_observe(o, partner, "fight", _witness_sev_mult, self)


## Žárliví nesou těžce, když se jejich blízký (vztah ≥ 40) baví s někým jiným.
func _check_jealousy(partner: Node3D, cfg: Dictionary) -> void:
	if world == null:
		return
	for o in world.get_sims():
		if o == self or o == partner or not o.has_method("command"):
			continue
		var jealousy := Traits.flag_strength(o.trait_profile, "jealous")
		if jealousy <= 0.0:
			continue
		if o._is_sleeping() or o.global_position.distance_to(global_position) > WITNESS_DIST:
			continue
		for pair in [[self, partner], [partner, self]]:
			var friend: Node3D = pair[0]
			var rival: Node3D = pair[1]
			if float(o.relationships.get(friend.sim_name, 0.0)) >= 40.0 and not o.mood.has_moodlet("zarli_" + String(rival.name)):
				o.mental.on_stressor("jealousy", 6.0 * jealousy, cfg)
				o.emotions.impulse("jealousy", friend.sim_name, jealousy)
				o.mood.add_moodlet("zarli_" + String(rival.name), "Žárlí na: " + rival.first_name(), "nastvany", -10.0 * jealousy, 240.0)
				o.relationships[rival.sim_name] = clampf(float(o.relationships.get(rival.sim_name, 0.0)) - 2.0 * jealousy, -100.0, 100.0)
				o.ledger.grudges[rival.sim_name] = clampf(o.ledger.grudge(rival.sim_name) + 3.0 * jealousy, 0.0, 100.0)
				o._detail_dirty = true
				if o.speech == "" and o.rng.randf() < 0.4 * jealousy:
					o.say(ActionLibrary.random_line("jealous", o.rng))
				break


func remember(text: String) -> void:
	var t := gendered(text)
	# Neopakovat stejnou vzpomínku během půl dne.
	for e in memories:
		if e["text"] == t and _clock.total_minutes - float(e["t"]) < 720.0:
			return
	memories.append({"t": _clock.total_minutes, "text": t})
	if memories.size() > MAX_MEMORIES:
		memories.pop_front()
	_chronicle_note(t)
	_detail_dirty = true
	memory_added.emit(self, t)


# ---------------------------------------------------------------- síť a HUD

func current_posture() -> String:
	return current_action.get("posture", "stand") if state == State.ACTING else "stand"


func _object_index(obj) -> int:
	if obj == null or world == null or not is_instance_valid(obj):
		return -1
	return world.get_smart_objects().find(obj)


## Přepočítá replikované vlastnosti. Synchronizer posílá jen změny (ON_CHANGE).
func _update_net(dm: float) -> void:
	net_label = "Soukromá chvíle" if current_action.get("id", "") == "adult_consensual_sex" else display_action()
	# Soukromé akce (terapie): ostatní vidí jen neutrální popisek – i cestou k nim, ne jen během nich.
	if state != State.IDLE and current_action.has("public_label"):
		net_label = String(current_action["public_label"])
	# Tajná schůzka se ostatním hráčům ukazuje jako obyčejné povídání (jinak by ji prozradil HUD, ne svět).
	if current_action.get("id", "") == "secret_date" and social_partner != null and is_instance_valid(social_partner):
		net_label = "Povídá si: " + social_partner.first_name()
	net_emotion = mood.emotion
	net_mood = int(round(mood.value))
	net_posture = current_posture()
	net_speech = speech
	var nb := PackedByteArray()
	nb.resize(Needs.KEYS.size())
	for i in Needs.KEYS.size():
		nb[i] = int(round(clampf(needs.values[Needs.KEYS[i]], 0.0, 100.0)))
	net_needs = nb
	if state == State.ACTING and current_action.has("id"):
		net_action = "private_moment|-1" if current_action["id"] == "adult_consensual_sex" else "%s|%d" % [current_action["id"], _object_index(target)]
		if current_action["id"] == "secret_date":
			net_action = "chat|-1"
		elif current_action.has("public_id"):
			net_action = "%s|-1" % String(current_action["public_id"])
	else:
		net_action = ""
	_detail_timer -= dm
	if _detail_dirty or _detail_timer <= 0.0:
		_detail_timer = DETAIL_INTERVAL
		_detail_dirty = false
		net_detail = _build_detail()


## (e) Soukromý mind detail + vstupy pro PsycheCinema (net_detail jde jen vlastníkovi postavy).
## elev = zvýšená fáze nálady jen při projevu diagnóz; drunk = opilost jen s povolenými závislostmi. Zaokrouhleno
## na 0,05, ať se detail neposílá kvůli šumu.
func _mind_detail() -> Dictionary:
	var cfg := mental_cfg()
	var m: Dictionary = mental.detail(cfg)
	m["elev"] = snappedf(clampf(float(psy.mood.elevation()), 0.0, 1.0), 0.05) if bool(cfg.get("conditions", true)) else 0.0
	m["drunk"] = snappedf(clampf(float(mental.alcohol), 0.0, 1.0), 0.05) if content_allowed("addiction") else 0.0
	return m


func _build_detail() -> Dictionary:
	var ml: Array = []
	for m in mood.all_moodlets():
		ml.append([String(m["label"]), int(m["strength"])])
	var rel := {}
	for n in relationships:
		rel[n] = int(relationships[n])
	var mem: Array = []
	for e in memories.slice(-5):
		mem.append([float(e["t"]), String(e["text"])])
	var grudge := {}
	for n in ledger.grudges:
		if float(ledger.grudges[n]) >= 10.0:
			grudge[n] = true
	var d := {"traits": trait_ids.duplicate(), "moodlets": ml, "rel": rel, "mem": mem,
		"queue": player_queue.size(), "mind": _mind_detail(), "grudge": grudge}
	# (a) Zúžené volby: jen stupně 0–3 podle druhu věty / osoby, jen vlastníkovi (net_detail je soukromý).
	var sh := strain_hud()
	if not sh.is_empty():
		d["strain"] = sh
	# Adaptivní hudba: soukromý tlak domácnosti (jen vlastník postavy, viz ScoreSnapshot).
	if world != null and is_instance_valid(world) and world.has_method("score_snapshot"):
		d["score"] = world.score_snapshot(self)
	# C5-fin: soukromý řádek o oblečení (ráno v pyžamu, ruční převlečení) – jen slova, bez čísel.
	var ol: String = outfit.private_line(_clock.get_day()) if _clock != null else ""
	if ol != "":
		d["outfit"] = ol
	# (g) Deník a kapitoly života – jen vlastníkovi (net_detail je soukromý), malý balík.
	var dp: Dictionary = chronicle.detail_payload()
	if not dp.is_empty():
		d["diary"] = dp
	# (a) Tělo podle života: jen kondice slovy, bez čísel a bez hodnocení postavy; jen vlastníkovi.
	var bl: String = body_drift.private_line() if body_change_enabled() else ""
	if bl != "":
		d["body"] = bl
	# (a) Vlastní místa: jen slova, jen vlastníkovi (moje postel, kdo mi do ní lezl).
	var terl: String = String(world.territory_line(self)) if world != null and is_instance_valid(world) \
		and world.has_method("territory_line") else ""
	if terl != "":
		d["territory"] = terl
	# Sociální deprivace: jen slova, jen vlastníkovi (net_detail jde jen jemu); vypnutá témata = nic.
	var iso: String = psy.socdep.private_line(psy.k(), grammar) if psy != null else ""
	if iso != "":
		d["isolation"] = iso
	return d


## (a) Vlastní místa: váha předmětu pro AI (svůj ×1,2, cizí postel ×0,45 / kritická potřeba ≥ 0,85, ničí 1,0).
func territory_object_weight(obj, critical: bool) -> float:
	if world == null or not is_instance_valid(world) or not world.has_method("territory_weight"):
		return 1.0
	return float(world.territory_weight(self, obj, critical))


## Emotional modulation is bounded: desires change, never lose agency.
func emotional_action_weight(action_id: String, tags: Array) -> float:
	return emotions.action_weight(action_id, tags)


## Naučené mlčení (LearnedSilence přes main): váha cíle pro „Svěřit se“ 0,15..1 (nikdy zákaz). Klient / bez dat 1,0.
func silence_target_weight(other: Node3D, action_id: String) -> float:
	if action_id != "confide" or world == null or not is_instance_valid(world) or not world.has_method("silence_target_weight"):
		return 1.0
	return float(world.silence_target_weight(self, other, ""))


func emotional_target_weight(who: String, action_id: String) -> float:
	if action_id not in ["chat", "confide"]:
		return 1.0
	var felt_safe := emotions.towards(who, "safety")
	var apprehension := emotions.towards(who, "fear") + emotions.towards(who, "anger")
	var bias := (felt_safe * 0.0011 - apprehension * 0.00055)
	# A deeply held self-belief modestly increases hesitation when approaching others,
	# but never creates a diagnosis, negative self-talk or a mandatory action.
	bias -= 0.04 * self_defectiveness_belief
	return clampf(1.0 + bias, 0.85, 1.12)


## Data pro HUD – stejný formát vrací i SimPuppet na klientu.
func hud_info() -> Dictionary:
	var nv := {}
	for k in Needs.KEYS:
		nv[k] = float(needs.values[k])
	var d := _build_detail()
	d["name"] = sim_name
	d["mood"] = mood.value
	d["emotion"] = mood.emotion
	d["action"] = display_action()
	d["needs"] = nv
	d["private"] = true
	# Not part of replicated _build_detail(): offline owner-only support hint.
	# An opt-in concern is never a SH action, graphic event or prediction.
	if world != null and is_instance_valid(world) and world.net != null and not world.net.is_networked():
		d["care"] = private_rejection_status()
		d["psyche_lines"] = psyche_private_lines()
		d["emotion_levels"] = emotions.levels.duplicate(true)
		d["crying"] = emotions.crying
		d["emotion_toward"] = emotions.top_people()
		if content_allowed("adult_intimacy"):
			d["sexual_arousal"] = intimacy.sexual_arousal
			d["sexual_preoccupation"] = intimacy.sexual_preoccupation
			d["libido"] = intimacy.libido_baseline
	return d


# ---------------------------------------------------------------- vizuál

func _face(dir: Vector3) -> void:
	if dir.length_squared() < 0.0001:
		return
	rotation.y = atan2(dir.x, dir.z)


func _update_visual() -> void:
	if visual == null or away:
		return
	visual.apply(current_posture(), mood.value, mood.emotion, sim_name, display_action(), speech, emotions.crying, String(current_action.get("id", "")) if state == State.ACTING else "")


# ---------------------------------------------------------------- dusno / studená válka

## ColdWar stav domácnosti (jen autorita; klientská loutka ho nemá) nebo null.
func _cold_war():
	if world == null or not is_instance_valid(world):
		return null
	var d = world.get("dynamics")
	if d == null:
		return null
	return d.get("cold_war")


## „Vyříkat si to“, které jen dostane odpověď (bez napětí / hned po pokusu) – nepotřebuje, aby
## se druhý připojil k rozhovoru, takže ho nezastaví ani nezahodí.
func _clear_air_answer_only(action: Dictionary, partner: Node3D) -> bool:
	if String(action.get("id", "")) != "clear_air" or partner == null:
		return false
	var cw = _cold_war()
	return cw != null and cw.clear_air_block(sim_name, partner.sim_name, now()) != ""


## „Vyříkat si to“ s partnerem ve studené válce / v dusnu. Výsledek: průlom, příměří, výbuch
## (skutečná hádka). Bez napětí nebo hned po minulém pokusu druhého NEPŘERUŠÍ – jen odpoví.
func _start_clear_air(partner: Node3D, act: Dictionary) -> void:
	var cw = _cold_war()
	var t := now()
	if cw == null:
		_abort()
		return
	var block: String = cw.clear_air_block(sim_name, partner.sim_name, t)
	if block != "":
		cw.stats[block] += 1
		say(ActionLibrary.random_line("clear_air", rng, true), partner)
		act["label"] = "Chce si to vyříkat: " + partner.first_name()
		act["duration"] = 6.0
		act["effects"] = {}
		partner.say(ActionLibrary.random_line("clear_air_" + block, partner.rng))
		last_clear_air = {"target": partner.sim_name, "outcome": block, "p": 0.0}
		current_action = act
		target = null
		_begin_acting()
		return
	var h: float = cw.heat(sim_name, partner.sim_name)
	var rel_avg := (float(relationships.get(partner.sim_name, 0.0)) + float(partner.relationships.get(sim_name, 0.0))) * 0.5
	var p: float = ColdWar.clear_air_p(h, Traits.sum_param(partner.trait_profile, "forgiveness"),
		Traits.sum_param(trait_profile, "forgiveness"), (mental.stress + partner.mental.stress) * 0.5,
		rel_avg, deescalation_chance(partner))
	var outcome: String = cw.resolve_clear_air(sim_name, partner.sim_name, p, rng.randf(), t)
	last_clear_air = {"target": partner.sim_name, "outcome": outcome, "p": p}
	say(ActionLibrary.random_line("clear_air", rng, true), partner)
	match outcome:
		"breakthrough":
			act["label"] = "Vyříkává si to s: " + partner.first_name()
			_social_outcome(partner, rng.randf_range(6.0, 10.0), "chat")
			for pr in [[self, partner], [partner, self]]:
				var a: Node3D = pr[0]
				var b: Node3D = pr[1]
				a.ledger.soften(b.sim_name, 15.0)
				a.mood.remove_moodlet("dusno_" + String(b.name))
				a.mood.remove_moodlet("hadka_" + String(b.name))
				a.add_joy_moodlet("vyrikali_" + String(b.name), "Vyříkali jsme si to: " + b.first_name(), "spokojeny", 8.0, 360.0)
				a.remember("Vyříkal(a) jsem si to – %s" % b.sim_name)
				if a.psy != null:
					a.psy.voice.resolve(memory_key(b), 0.5)
				a.inner_positive("relief", b)
		"truce":
			act["label"] = "Uzavírá příměří s: " + partner.first_name()
			_social_outcome(partner, 2.0, "chat")
			for pr in [[self, partner], [partner, self]]:
				var a2: Node3D = pr[0]
				var b2: Node3D = pr[1]
				a2.ledger.soften(b2.sim_name, 5.0)
				a2.mood.add_moodlet("primeri_" + String(b2.name), "Aspoň příměří", "spokojeny", 3.0, 240.0)
				if a2.psy != null:
					a2.psy.voice.resolve(memory_key(b2), 0.2)
		_:
			act["label"] = "Hádá se s: " + partner.first_name()
			act["effects"] = {"social": 8.0, "fun": -8.0}
			act["duration"] = 20.0
			_social_outcome(partner, -rng.randf_range(8.0, 14.0), "argue")
			for pr in [[self, partner], [partner, self]]:
				var a3: Node3D = pr[0]
				var b3: Node3D = pr[1]
				a3.mental.on_stressor("argue", 6.0 * Traits.mult_param(a3.trait_profile, "stress_gain"), a3.mental_cfg())
				var lbl: String = ("Chtěl(a) jsem to vyřešit a vybuchlo to".replace("(a)", Grammar.past(a3.grammar))) if a3 == self else "Zase hádka: " + b3.first_name()
				a3.mood.add_moodlet("vybuch_" + String(b3.name), lbl, "nastvany", -8.0, 300.0)
	var partner_act: Dictionary = act.duplicate(true)
	partner_act["label"] = String(act["label"]).split(":")[0] + ": " + first_name()
	partner.join_social(self, partner_act)
	partner.say(ActionLibrary.random_line("clear_air_" + outcome, partner.rng))
	var ok := outcome != "blowup"
	_social_positive = ok
	partner._social_positive = ok
	_detail_dirty = true
	partner._detail_dirty = true
	conversation.emit(self, partner, {"success": ok, "argued": not ok, "outcome": "chat" if ok else "argue",
		"avg_mood": (mood.value + partner.mood.value) * 0.5, "complaint": "", "deescalated": false, "p": p,
		"clear_air": true})
	current_action = act
	social_partner = partner
	_begin_acting()


## Romance domácnosti (jen autorita; klientská loutka ji nemá) nebo null.
func _romance():
	if world == null or not is_instance_valid(world):
		return null
	var d = world.get("dynamics")
	if d == null:
		return null
	return d.get("romance")


## (c) Coming out (DisclosureHooks): reakce posluchače rozhoduje autorita (přijetí / čas / odmítnutí; postava jiného
## hráče jen „vyslechne“). Veřejně jen „Svěřuje se“ a obecné repliky – co přesně postava řekla, je v soukromých řádcích.
func _start_come_out(partner: Node3D, act: Dictionary) -> void:
	var ev: Dictionary = world.disclosure_come_out(self, partner) if world != null and world.has_method("disclosure_come_out") \
		else {"outcome": "blocked", "block": "unknown"}
	var outcome := String(ev.get("outcome", "blocked"))
	if outcome == "blocked":
		if by_player and world != null and world.has_method("disclosure_block_text"):
			say(gendered(world.disclosure_block_text(String(ev.get("block", "")))))
		act["label"] = "Chtěl(a) něco říct: ".replace("(a)", Grammar.past(grammar)) + partner.first_name()
		act["duration"] = 5.0
		act["effects"] = {}
		current_action = act
		target = null
		_begin_acting()
		return
	say(String(ev.get("opener", "")), partner)
	act["label"] = "Svěřuje se: " + partner.first_name()
	var partner_act: Dictionary = act.duplicate(true)
	partner_act["label"] = "Naslouchá: " + first_name()
	partner_act["effects"] = {"social": 4.0}
	partner.join_social(self, partner_act)
	partner.say(String(ev.get("reply", "")), self)
	var warm := outcome in ["accept", "heard"]
	_social_positive = warm
	partner._social_positive = outcome != "reject"
	if outcome == "reject":
		act["effects"] = {"social": 2.0, "fun": -6.0}
	_detail_dirty = true
	partner._detail_dirty = true
	conversation.emit(self, partner, {"success": warm, "argued": false,
		"outcome": "chat" if warm else "awkward", "avg_mood": (mood.value + partner.mood.value) * 0.5,
		"complaint": "", "deescalated": false, "p": float(ev.get("p", {}).get("accept", 0.0)), "disclosure": true})
	current_action = act
	social_partner = partner
	_begin_acting()


## (g) Ozvěna kapitol (ChapterEchoHooks): nabídka rozhovoru o jizvě / rozhovor o vlastní jizvě. Výsledek rozhoduje
## autorita hned (přijetí, kvalita naslouchání); veřejně jen obecný popisek a repliky, téma je v soukromých řádcích.
func _start_echo(partner: Node3D, act: Dictionary) -> void:
	var aid := String(act.get("id", ""))
	var ev: Dictionary = world.echo_start(self, partner, aid) if world != null and world.has_method("echo_start") \
		else {"outcome": "blocked", "block": "unknown"}
	var outcome := String(ev.get("outcome", "blocked"))
	if outcome == "blocked":
		if by_player and world != null and world.has_method("echo_block_text"):
			say(gendered(world.echo_block_text(String(ev.get("block", "")))))
		act["label"] = "Chtěl(a) si promluvit: ".replace("(a)", Grammar.past(grammar)) + partner.first_name()
		act["duration"] = 5.0
		act["effects"] = {}
		current_action = act
		target = null
		_begin_acting()
		return
	say(String(ev.get("opener", "")), partner)
	var talking := outcome in ["talk", "brushed", "noted"] and not (aid == "offer_talk" and outcome == "noted")
	# Kdo mluví: u talk_past jednající, u přijaté nabídky (offer_talk) ten druhý – nabízející poslouchá.
	var listening := talking and aid == "offer_talk"
	act["label"] = ("Naslouchá: " if listening else ("Mluví od srdce: " if talking else "Nabízí rozhovor: ")) + partner.first_name()
	if not talking:
		act["duration"] = 8.0
		act["effects"] = {"social": 3.0}
	elif outcome == "brushed":
		act["duration"] = 12.0
		act["effects"] = {"social": 2.0, "fun": -4.0}
	var partner_act: Dictionary = act.duplicate(true)
	partner_act["label"] = ("Mluví od srdce: " if listening else ("Naslouchá: " if talking else "Odpovídá: ")) + first_name()
	partner_act["effects"] = {"social": 6.0 if talking else 2.0}
	partner.join_social(self, partner_act)
	partner.say(String(ev.get("reply", "")), self)
	var warm := outcome in ["talk", "noted"]
	_social_positive = warm
	partner._social_positive = outcome != "brushed"
	_detail_dirty = true
	partner._detail_dirty = true
	conversation.emit(self, partner, {"success": warm, "argued": false,
		"outcome": "chat" if warm else "awkward", "avg_mood": (mood.value + partner.mood.value) * 0.5,
		"complaint": "", "deescalated": false, "p": float(ev.get("p", 0.0)), "chapter_echo": true})
	current_action = act
	social_partner = partner
	_begin_acting()


## (c) Tajemství z čekárny (ClinicSecretHooks): před posluchačem `partner` vynést, koho jsem potkal(a) na poliklinice.
## Oběť (sok) i celé vyhodnocení určuje autorita (main.clinic_secret_start). Nahlas jen neutrální repliky a popisek
## „Šušká si“ – nic o klinice. Hra to ničím neodměňuje.
func _start_clinic_secret(partner: Node3D, act: Dictionary) -> void:
	var ev: Dictionary = world.clinic_secret_start(self, partner, String(act.get("id", ""))) \
		if world != null and world.has_method("clinic_secret_start") else {"outcome": "blocked", "block": "unknown"}
	var outcome := String(ev.get("outcome", "blocked"))
	if outcome == "blocked":
		if by_player and world != null and world.has_method("clinic_secret_block_text"):
			say(gendered(world.clinic_secret_block_text(String(ev.get("block", "")))))
		act["label"] = "Rozmýšlí si to: " + partner.first_name()
		act["public_label"] = "Rozmýšlí si to"
		act["duration"] = 5.0
		act["effects"] = {}
		current_action = act
		target = null
		_begin_acting()
		return
	say(String(ev.get("opener", "")))
	act["label"] = "Šušká si s: " + partner.first_name()
	act["public_label"] = "Šušká si s: " + partner.first_name()
	var partner_act: Dictionary = act.duplicate(true)
	partner_act["label"] = "Poslouchá: " + first_name()
	partner_act["public_label"] = "Poslouchá: " + first_name()
	partner_act["effects"] = {"social": 2.0}
	partner.join_social(self, partner_act)
	partner.say(String(ev.get("reply", "")))
	_social_positive = outcome != "condemned"
	partner._social_positive = false
	_detail_dirty = true
	partner._detail_dirty = true
	current_action = act
	social_partner = partner
	_begin_acting()


## (c) Říct oběti, kdo ji vynesl (ClinicSecretHooks.tell_start): `partner` = oběť. Tón volí hráč(ka); všechno ověřuje
## a vyhodnocuje autorita (main.clinic_tell_start). Nahlas jen „někdo o tobě něco roznáší“ – nic o klinice.
func _start_clinic_tell(partner: Node3D, act: Dictionary) -> void:
	var ev: Dictionary = world.clinic_tell_start(self, partner, String(act.get("id", ""))) \
		if world != null and world.has_method("clinic_tell_start") else {"outcome": "blocked", "block": "unknown"}
	if String(ev.get("outcome", "blocked")) != "told":
		if by_player and world != null and world.has_method("clinic_secret_block_text"):
			say(gendered(world.clinic_secret_block_text(String(ev.get("block", "")))))
		act["label"] = "Rozmýšlí si to: " + partner.first_name()
		act["public_label"] = "Rozmýšlí si to"
		act["duration"] = 5.0
		act["effects"] = {}
		current_action = act
		target = null
		_begin_acting()
		return
	say(String(ev.get("opener", "")))
	act["label"] = "Mluví s: " + partner.first_name()
	act["public_label"] = "Šušká si s: " + partner.first_name()
	var partner_act: Dictionary = act.duplicate(true)
	partner_act["label"] = "Poslouchá: " + first_name()
	partner_act["public_label"] = "Poslouchá: " + first_name()
	partner_act["effects"] = {"social": 1.0}
	partner.join_social(self, partner_act)
	partner.say(String(ev.get("reply", "")))
	_social_positive = String(ev.get("tone", "")) != "cold"
	partner._social_positive = String(ev.get("tone", "")) == "defend"
	_detail_dirty = true
	partner._detail_dirty = true
	current_action = act
	social_partner = partner
	_begin_acting()


## (c) Napsat oběti zprávou, kdo ji vynesl (16. 12. 2026, Grok #716/1): bez chůze a bez rozhovoru – adresát může být
## pryč nebo spát (pak si to přečte po probuzení, ClinicSecretHooks.tick). Ověřuje a vyhodnocuje autorita.
func _start_clinic_text(partner: Node3D, act: Dictionary) -> void:
	var ev: Dictionary = world.clinic_tell_start(self, partner, String(act.get("id", ""))) \
		if world != null and world.has_method("clinic_tell_start") else {"outcome": "blocked", "block": "unknown"}
	if String(ev.get("outcome", "blocked")) != "told":
		if by_player and world != null and world.has_method("clinic_secret_block_text"):
			say(gendered(world.clinic_secret_block_text(String(ev.get("block", "")))))
		act["label"] = "Rozmýšlí si to: " + partner.first_name()
		act["public_label"] = "Rozmýšlí si to"
		act["duration"] = 5.0
	else:
		act["label"] = "Píše zprávu: " + partner.first_name() + (" (zatím nečetl/a)" if bool(ev.get("queued", false)) else "")
	act["effects"] = {}
	current_action = act
	target = null
	_detail_dirty = true
	_begin_acting()


## Profil pro Romance.fits: věk, aromantičnost, romantická přitažlivost a skupina podle genderové
## identity (NE podle těla ani jména). Soukromé – čte jen autorita, nikam se nereplikuje.
func romance_profile() -> Dictionary:
	return {"age": intimacy.age, "aromantic": intimacy.aromantic,
		"attracted_to": intimacy.romantic_attraction.duplicate(), "group": romance_group}


## Ovládá postavu v MP nějaký hráč? (Pak za ni AI na romantický návrh neodpovídá.)
func romance_owned_by_player() -> bool:
	if world == null or not is_instance_valid(world):
		return false
	var n = world.get("net")
	return n != null and is_instance_valid(n) and n.has_method("owner_peer_of") and int(n.owner_peer_of(String(name))) != 0


## Odpověď hráče na návrh (ProposalPolicy), kterou server přiložil k příkazu: platí jen pro tuto cílovou
## postavu a jen dokud ji ovládá týž peer. Klient tyto klíče do akce dát nemůže – server akci staví
## z ActionLibrary a klíče přidává až po odpovědi vlastníka cíle. Když je výsledek strukturálně daný (zadaný
## cíl, dotírání), dialog se neotevírá a server pošle zápornou odpověď druhu; "auto" zůstává jen pro kompatibilitu.
static func _consent_answer(partner: Node, act: Dictionary) -> String:
	var by := String(act.get("consent_by", ""))
	if by == "" or partner == null or by != String(partner.name):
		return ""
	if typeof(act.get("consent_peer", null)) != TYPE_INT or int(act["consent_peer"]) != _owner_peer(partner):
		return ""
	return String(act.get("consent_answer", ""))


static func _owner_peer(s: Node) -> int:
	if s == null or s.get("world") == null or not is_instance_valid(s.world):
		return 0
	var n = s.world.get("net")
	if n == null or not is_instance_valid(n) or not n.has_method("owner_peer_of"):
		return 0
	return int(n.owner_peer_of(String(s.name)))


## (d) Návrhy NPC hráčům (9. 12. 2026): smí tahle AI postava bez hráče (NPC) navrhnout `kind` postavě JINÉHO
## hráče? Rozhoduje jen server (NetSession.npc_proposal_block: vlastnictví, dospělost, blokace, odstupy, mute).
## Offline, na klientu a u postav ovládaných hráčem vždy false – skóre AI pak zůstane 0 jako dřív.
func npc_can_propose(other: Node, kind: String) -> bool:
	if other == null or world == null or not is_instance_valid(world):
		return false
	var n = world.get("net")
	if n == null or not is_instance_valid(n) or not n.has_method("npc_proposal_block"):
		return false
	return String(n.npc_proposal_block(self, other, kind)) == ""


## Úvodní replika NPC podle druhu návrhu (stejné věty jako u skutečné akce).
const NPC_PROPOSE_OPENER := {"ask_out": "ask_out", "flirt": "flirt", "secret_date": "secret_date", "bury_hatchet": "hatchet"}


## NPC místo „odpovědi AI za hráče“ otevře návrh (ProposalPolicy) – hráč cílové postavy odpoví sám v dialogu
## a jeho odpověď se vrátí jako příkaz NPC s consent klíči (NetSession._proposal_deliver). NPC zatím jen
## krátce osloví a jde dál (bez změny vztahu). Spotřebuje odstup AI pro daný druh, aby to NPC hned nezkoušelo
## znovu. true = návrh otevřen. Jen vlastní rozhodnutí AI (ne příkaz) a jen bez přiložené odpovědi.
func _npc_propose(partner: Node3D, act: Dictionary, kind: String) -> bool:
	if by_player or String(act.get("consent_by", "")) != "" or partner == null or not is_instance_valid(partner):
		return false
	if world == null or not is_instance_valid(world):
		return false
	var n = world.get("net")
	if n == null or not is_instance_valid(n) or not n.has_method("npc_propose"):
		return false
	if String(n.npc_propose(self, partner, kind)) != "":
		return false
	var t := now()
	match kind:
		"ask_out":
			var ro = _romance()
			if ro != null:
				ro.note_ai_ask(sim_name, t)
			last_romance = {"action": kind, "target": partner.sim_name, "outcome": "proposed", "p": 0.0}
		"flirt", "secret_date":
			var inf = _infidelity()
			if inf != null:
				inf.note_ai(sim_name, "flirt" if kind == "flirt" else "date", t)
			last_infidelity = {"action": kind, "target": partner.sim_name, "outcome": "proposed", "p": 0.0, "betrays": {}}
		"bury_hatchet":
			var rv = _rivalry()
			if rv != null:
				rv.note_ai(sim_name, "hatchet", t)
			last_rivalry = {"action": kind, "target": String(partner.sim_name), "outcome": "proposed", "p": 0.0}
	say(ActionLibrary.random_line(String(NPC_PROPOSE_OPENER.get(kind, "ask_out")), rng, true).replace("(a)", Grammar.past(grammar)), partner)
	act["label"] = "Čeká na odpověď: " + partner.first_name()
	act["duration"] = 6.0
	act["effects"] = {}
	current_action = act
	target = null
	_begin_acting()
	return true


## Krátká výměna bez změny vztahu (blokace pozvání / rozchod s někým, s kým postava nechodí).
func _romance_short_reply(partner: Node3D, act: Dictionary, opener: String, reply: String, label: String, outcome: String) -> void:
	say(ActionLibrary.random_line(opener, rng).replace("(a)", Grammar.past(grammar)))
	act["label"] = label + partner.first_name()
	act["duration"] = 6.0
	act["effects"] = {}
	partner.say(ActionLibrary.random_line(reply, partner.rng).replace("(a)", Grammar.past(partner.grammar)))
	last_romance = {"action": String(act.get("id", "")), "target": partner.sim_name, "outcome": outcome, "p": 0.0}
	current_action = act
	target = null
	_begin_acting()


## „Pozvat na rande“. Odpověď: ano (začnou spolu chodit) / ještě ne / ne / mám někoho / „nedá si
## říct“ (opakované dotírání po odmítnutí – druhého to štve a vztah to poškodí). Odmítnutí je
## skutečné odmítnutí (RejectionResponse; tlumí se podle nastavení obsahu jako ostatní psychika).
func _start_ask_out(partner: Node3D, act: Dictionary) -> void:
	var ro = _romance()
	var t := now()
	if ro == null:
		_abort()
		return
	var block: String = ro.ask_block(sim_name, partner.sim_name, t)
	# Pojistka (audit Gemini): postava JINÉHO hráče v MP neodpovídá automaticky, ani když se vlastnictví
	# změnilo mezi zadáním a provedením příkazu (server takový příkaz odmítá už při zadání).
	var consent := _consent_answer(partner, act)
	if block == "" and consent == "" and partner.romance_owned_by_player() and _owner_peer(partner) != _owner_peer(self):
		if _npc_propose(partner, act, "ask_out"):
			return
		block = "not_now"
	if block != "":
		ro.stats["blocked"] += 1
		_romance_short_reply(partner, act, "ask_out", "ask_out_already" if block == "already" else "ask_out_not_now",
			"Zve na rande: ", block)
		return
	var p: float = Romance.accept_p(float(partner.relationships.get(sim_name, 0.0)), partner.ledger.trust_in(sim_name),
		float(partner.mood.value))
	# Hod se čerpá vždy (stejný průběh rng s odpovědí hráče i bez ní); odpověď hráče cílové postavy ho nahradí.
	var roll := rng.randf()
	var force_fit := false
	match consent:
		"yes":
			p = 1.0
			roll = 0.0
			force_fit = true
		"not_yet":
			p = 0.0
			roll = 0.0
			force_fit = true
		"no", "auto":
			p = 0.0
			roll = 0.999999
	var outcome: String = ro.resolve_ask(sim_name, partner.sim_name, romance_profile(), partner.romance_profile(), p, roll, t, force_fit)
	if not by_player:
		ro.note_ai_ask(sim_name, t)  # odstup AI pozvánek; hráčův příkaz ho nespotřebuje
	last_romance = {"action": "ask_out", "target": partner.sim_name, "outcome": outcome, "p": p}
	say(ActionLibrary.random_line("ask_out", rng, true).replace("(a)", Grammar.past(grammar)), partner)
	var partner_label := ""
	match outcome:
		"yes":
			act["label"] = "Má rande s: " + partner.first_name()
			partner_label = "Má rande s: "
			_social_outcome(partner, rng.randf_range(4.0, 8.0), "chat")
			for pr in [[self, partner], [partner, self]]:
				var a: Node3D = pr[0]
				var b: Node3D = pr[1]
				a.add_joy_moodlet("rande_" + String(b.name), "Chodíme spolu: " + b.first_name(), "stastny", 10.0, 1440.0)
				a.remember("Začali jsme spolu chodit – %s" % b.sim_name)
				a.emotions.impulse("life_good", b.sim_name, 0.8)
				a._detail_dirty = true
		"not_yet":
			act["label"] = "Zve na rande: " + partner.first_name()
			partner_label = "Váhá: "
			_social_outcome(partner, 1.0, "chat")
			mood.add_moodlet("mozna_" + String(partner.name), "Možná, jednou?: " + partner.first_name(), "nesvuj", -2.0, 360.0)
		_:
			act["label"] = "Dostává košem od: " + partner.first_name()
			act["duration"] = 10.0
			act["effects"] = {"fun": -4.0}
			partner_label = "Odmítá: "
			mood.add_moodlet("kosem_" + String(partner.name),
				"Dostal(a) jsem košem: ".replace("(a)", Grammar.past(grammar)) + partner.first_name(), "smutny", -8.0, 720.0)
			_on_rejection_cue("real", partner)
			remember("Dostal(a) jsem košem – %s" % partner.sim_name)
			if outcome == "pushy":
				# Hranice byla řečena dvakrát. Dotírání není romantika – druhého to štve a vztah to nese.
				partner.relationships[sim_name] = clampf(float(partner.relationships.get(sim_name, 0.0)) - 6.0, -100.0, 100.0)
				partner.ledger.grudges[sim_name] = clampf(partner.ledger.grudge(sim_name) + 6.0, 0.0, 100.0)
				partner.mood.add_moodlet("neda_si_rict_" + String(name), "Nedá si říct: " + first_name(), "nastvany", -6.0, 480.0)
				partner.mental.on_stressor("pressure", 2.0 * Traits.mult_param(partner.trait_profile, "stress_gain"), partner.mental_cfg())
	var partner_act: Dictionary = act.duplicate(true)
	partner_act["label"] = partner_label + first_name()
	partner.join_social(self, partner_act)
	partner.say(ActionLibrary.random_line("ask_out_" + outcome, partner.rng).replace("(a)", Grammar.past(partner.grammar)))
	var warm := outcome in ["yes", "not_yet"]
	_social_positive = warm
	partner._social_positive = outcome != "pushy"
	_detail_dirty = true
	partner._detail_dirty = true
	conversation.emit(self, partner, {"success": warm, "argued": outcome == "pushy",
		"outcome": "chat" if warm else ("argue" if outcome == "pushy" else "awkward"),
		"avg_mood": (mood.value + partner.mood.value) * 0.5, "complaint": "", "deescalated": false, "p": p,
		"romance": true})
	current_action = act
	social_partner = partner
	_begin_acting()


## „Rozejít se“. Bolí podle závazku a podle toho, jak spokojený byl ten druhý; reakce: zraněná /
## naštvaná / úleva (když už to nefungovalo ani jemu/jí). Následky trvají: zlomené srdce, zášť nebo
## vina, dusno doma (bydlí-li spolu), trapné chvíle s ex. Nic z toho hra neodměňuje.
func _start_break_up(partner: Node3D, act: Dictionary) -> void:
	var ro = _romance()
	var t := now()
	if ro == null:
		_abort()
		return
	var info: Dictionary = ro.breakup(sim_name, partner.sim_name, t)
	if info.is_empty():
		_romance_short_reply(partner, act, "break_up", "break_up_nothing", "Chce se rozejít: ", "nothing")
		return
	var c := float(info["commitment"])
	var my_sat := float(info["sat_a"])
	var their_sat := float(info["sat_b"])
	var hurt := clampf((0.4 + 0.6 * c) * (0.5 + their_sat), 0.15, 1.5)
	var reaction := "hurt"
	if their_sat < Romance.LOW:
		reaction = "relief"
		hurt *= 0.4
	elif partner.rng.randf() > deescalation_chance(partner) + 0.25:
		reaction = "angry"
	last_romance = {"action": "break_up", "target": partner.sim_name, "outcome": reaction, "hurt": hurt,
		"commitment": c, "status_before": String(info["status_before"])}
	say(ActionLibrary.random_line("break_up", rng, true).replace("(a)", Grammar.past(grammar)), partner)
	act["label"] = "Rozchází se s: " + partner.first_name()
	if reaction == "angry":
		act["effects"] = {"social": 4.0, "fun": -10.0}
	# Ten, s kým se končí.
	var pcfg: Dictionary = partner.mental_cfg()
	partner.mood.remove_moodlet("rande_" + String(name))
	partner.mood.remove_moodlet("spolu_vazne_" + String(name))
	partner.mood.add_moodlet("rozchod_" + String(name),
		"Rozešel(a) se se mnou: ".replace("(a)", Grammar.past(grammar)) + first_name(), "smutny",
		-(6.0 + 16.0 * hurt), 1440.0 * (1.0 + 2.0 * hurt))
	partner.mental.on_stressor("breakup", 10.0 * hurt * Traits.mult_param(partner.trait_profile, "stress_gain"), pcfg)
	if reaction != "relief":
		partner._on_rejection_cue("real", self)
	partner.emotions.impulse("rejection_real" if reaction != "relief" else "life_bad", sim_name, clampf(hurt, 0.2, 1.0))
	partner.relationships[sim_name] = clampf(float(partner.relationships.get(sim_name, 0.0)) - (6.0 + 18.0 * hurt), -100.0, 100.0)
	partner.ledger.grudges[sim_name] = clampf(partner.ledger.grudge(sim_name) + 12.0 * hurt * (1.5 if reaction == "angry" else 1.0), 0.0, 100.0)
	partner.remember(("%s se se mnou rozešel(a)" % sim_name).replace("(a)", Grammar.past(grammar)))
	# Ten, kdo končí: taky to není zadarmo (smutek podle závazku, vina podle toho, jak to druhého bolí).
	mood.remove_moodlet("rande_" + String(partner.name))
	mood.remove_moodlet("spolu_vazne_" + String(partner.name))
	mood.add_moodlet("rozchod_" + String(partner.name), "Rozchod: " + partner.first_name(), "smutny",
		-(3.0 + 7.0 * c), 1440.0 * (0.5 + c))
	if my_sat < 0.2:
		add_joy_moodlet("volnost", "Konečně volnost", "spokojeny", 4.0, 720.0)
	ledger.guilt[partner.sim_name] = clampf(ledger.guilt_of(partner.sim_name) + 10.0 * c * their_sat, 0.0, 100.0)
	mental.on_stressor("breakup", 3.0 * (0.5 + c) * Traits.mult_param(trait_profile, "stress_gain"), mental_cfg())
	relationships[partner.sim_name] = clampf(float(relationships.get(partner.sim_name, 0.0)) - (4.0 + 6.0 * c), -100.0, 100.0)
	remember("Rozešel(a) jsem se – %s" % partner.sim_name)
	# Pod jednou střechou po rozchodu zůstává dusno (žár studené války, ne „hádka“ – ta přijde jen při výbuchu).
	var cw = _cold_war()
	if cw != null:
		cw.note(sim_name, partner.sim_name, "breakup", t)
	# Rozchod je novinka: kdo je u toho, ten to ví (drb „breakup“ vztahy posluchačů nemění).
	if world != null and world.has_method("gossip_observe"):
		for o in _onlookers(partner, WITNESS_DIST):
			world.gossip_observe(o, self, "breakup", 1.0, partner)
	var partner_act: Dictionary = act.duplicate(true)
	partner_act["label"] = "Rozchod s: " + first_name()
	partner.join_social(self, partner_act)
	partner.say(ActionLibrary.random_line("break_up_" + reaction, partner.rng).replace("(a)", Grammar.past(partner.grammar)))
	_social_positive = reaction == "relief"
	partner._social_positive = reaction == "relief"
	_detail_dirty = true
	partner._detail_dirty = true
	conversation.emit(self, partner, {"success": reaction == "relief", "argued": reaction == "angry",
		"outcome": "argue" if reaction == "angry" else "awkward",
		"avg_mood": (mood.value + partner.mood.value) * 0.5, "complaint": "", "deescalated": false, "p": hurt,
		"romance": true})
	current_action = act
	social_partner = partner
	_begin_acting()


# ------------------------------------------------------------------ nevěra a žárlivost (Infidelity)

## Nevěra / podezření domácnosti (jen autorita; klientská loutka je nemá) nebo null.
## Rivalita domácnosti (jen autorita; klientská loutka ji nemá) nebo null.
func _rivalry():
	if world == null or not is_instance_valid(world):
		return null
	var d = world.get("dynamics")
	if d == null:
		return null
	return d.get("rivalry")


## Krátká výměna bez následků u rivality (blokace, MP pojistka).
func _rivalry_short_reply(partner: Node3D, act: Dictionary, opener: String, reply: String, label: String) -> void:
	say(ActionLibrary.random_line(opener, rng).replace("(a)", Grammar.past(grammar)))
	act["label"] = label + partner.first_name()
	act["duration"] = 5.0
	act["effects"] = {}
	if reply != "":
		partner.say(ActionLibrary.random_line(reply, partner.rng).replace("(a)", Grammar.past(partner.grammar)))
	current_action = act
	target = null
	_begin_acting()


## Pomluva soka před posluchačem `partner`. Soka i celé vyhodnocení určuje autorita (main.rivalry_slander);
## tady jen repliky, štítky a svědomí autora. Hra pomluvu ničím neodměňuje.
func _start_slander(partner: Node3D, act: Dictionary) -> void:
	var rv = _rivalry()
	if rv == null or world == null or not world.has_method("rivalry_slander"):
		_abort()
		return
	var t := now()
	var ev: Dictionary = world.rivalry_slander(self, partner)
	var outcome := String(ev.get("outcome", "blocked"))
	last_rivalry = {"action": "slander_rival", "target": String(partner.sim_name), "outcome": outcome,
		"block": String(ev.get("block", "")), "rival": String(ev.get("rival", "")),
		"reported": bool(ev.get("reported", false))}
	if not by_player:
		rv.note_ai(sim_name, "slander", t)  # odstup AI; hráčův příkaz ho nespotřebuje (server má vlastní odstup)
	if outcome == "blocked":
		_rivalry_short_reply(partner, act, "slander_blocked", "", "Rozmýšlí si to: ")
		return
	act["label"] = "Pomlouvá soka před: " + partner.first_name()
	var partner_act: Dictionary = act.duplicate(true)
	partner_act["label"] = "Poslouchá řeči od: " + first_name()
	partner_act["effects"] = {"social": 2.0}
	partner.join_social(self, partner_act)
	partner.say(ActionLibrary.random_line("slander_" + outcome, partner.rng).replace("(a)", Grammar.past(partner.grammar)))
	if outcome == "saw_through":
		mood.add_moodlet("pomluva_neprosla", "Prokoukl(a) mě: ".replace("(a)", Grammar.past(partner.grammar))
			+ partner.first_name(), "nesvuj", -4.0, 240.0)
	# Svědomí: poctivější autor si to vyčítá (vina vůči sokovi); velmi nepoctivý skoro ne.
	var hon := float(infidelity_profile("")["honesty"])
	var rival_name := String(ev.get("rival", ""))
	if hon >= 0.35 and rival_name != "":
		ledger.on_hurt_other(rival_name, 4.0 + 10.0 * hon)
	var ok := outcome != "saw_through"
	_social_positive = ok
	partner._social_positive = ok
	_detail_dirty = true
	partner._detail_dirty = true
	current_action = act
	social_partner = partner
	_begin_acting()


## „Zakopat válečnou sekeru“ se sokem `partner`: přijetí = rivalita obou směrů opadne a přibude respekt;
## odmítnutí = odstup 2 dny. Bez rivality nebo hned po odmítnutí jen krátká odpověď (nikoho nepřeruší).
func _start_hatchet(partner: Node3D, act: Dictionary) -> void:
	var rv = _rivalry()
	if rv == null:
		_abort()
		return
	var t := now()
	var block: String = rv.hatchet_block(sim_name, partner.sim_name, t)
	var consent := _consent_answer(partner, act)
	# Pojistka: postava JINÉHO hráče v MP za něj AI nepřijme ani neodmítne (server to odmítá už při zadání).
	if block == "" and consent == "" and partner.has_method("romance_owned_by_player") and partner.romance_owned_by_player() \
			and _owner_peer(partner) != _owner_peer(self):
		if _npc_propose(partner, act, "bury_hatchet"):
			return
		block = "not_now"
	if not by_player:
		rv.note_ai(sim_name, "hatchet", t)
	if block != "":
		last_rivalry = {"action": "bury_hatchet", "target": String(partner.sim_name), "outcome": block, "p": 0.0}
		_rivalry_short_reply(partner, act, "hatchet", "hatchet_" + ("not_now" if block == "self" else block), "Chce to zakopat: ")
		return
	var hon := float(infidelity_profile("")["honesty"])
	var p: float = Rivalry.hatchet_p(rv.heat(partner.sim_name, sim_name, t), Traits.sum_param(partner.trait_profile, "forgiveness"),
		float(partner.relationships.get(sim_name, 0.0)), hon)
	var roll := rng.randf()
	match consent:
		"accept":
			p = 1.0
			roll = 0.0
		"refuse":
			p = 0.0
			roll = 0.999999
	var outcome: String = rv.resolve_hatchet(sim_name, partner.sim_name, p, roll, t)
	last_rivalry = {"action": "bury_hatchet", "target": String(partner.sim_name), "outcome": outcome, "p": p}
	say(ActionLibrary.random_line("hatchet", rng, true).replace("(a)", Grammar.past(grammar)), partner)
	var partner_act: Dictionary = act.duplicate(true)
	if outcome == "accepted":
		act["label"] = "Zakopává válečnou sekeru s: " + partner.first_name()
		partner_act["label"] = "Zakopává válečnou sekeru s: " + first_name()
		for pr in [[self, partner], [partner, self]]:
			var x: Node3D = pr[0]
			var y: Node3D = pr[1]
			x.relationships[y.sim_name] = clampf(float(x.relationships.get(y.sim_name, 0.0)) + 6.0, -100.0, 100.0)
			x.ledger.soften(y.sim_name, 10.0)
			x.mood.remove_moodlet("sok_" + String(y.name))
			x.add_joy_moodlet("sekera_" + String(y.name), "Zakopali jsme válečnou sekeru: " + y.first_name(), "spokojeny", 5.0, 360.0)
			x.remember("Usmířil(a) jsem se se sokem – %s".replace("(a)", Grammar.past(x.grammar)) % y.sim_name)
	else:
		act["label"] = "Chce to zakopat: " + partner.first_name()
		act["effects"] = {"social": 1.0}
		partner_act["label"] = "Odmítá usmíření od: " + first_name()
		mood.add_moodlet("sekera_ne_" + String(partner.name), "Odmítl(a) mě: ".replace("(a)", Grammar.past(partner.grammar))
			+ partner.first_name(), "nastvany", -4.0, 240.0)
	partner.join_social(self, partner_act)
	partner.say(ActionLibrary.random_line("hatchet_" + outcome, partner.rng).replace("(a)", Grammar.past(partner.grammar)))
	_social_positive = outcome == "accepted"
	partner._social_positive = outcome == "accepted"
	_detail_dirty = true
	partner._detail_dirty = true
	current_action = act
	social_partner = partner
	_begin_acting()


func _infidelity():
	if world == null or not is_instance_valid(world):
		return null
	var d = world.get("dynamics")
	if d == null:
		return null
	return d.get("infidelity")


## Je postava `n` vzhůru a blíž než `dist`? (AI si tajnou schůzku nedá s partnerem za zády.)
func partner_nearby(n: String, dist: float) -> bool:
	var p := _sim_by_name(n)
	return p != null and not p._is_sleeping() and p.global_position.distance_to(global_position) < dist


## Profil pro Infidelity (soukromý, jen autorita): spokojenost ve vztahu s `partner_name`, poctivost
## (HEXACO 0..1), impulzivita a žárlivost (síla rysu 0..1).
func infidelity_profile(partner_name: String) -> Dictionary:
	var ro = _romance()
	var sat := Romance.SAT_BASE
	if ro != null and partner_name != "":
		sat = ro.satisfaction(sim_name, partner_name)
	var h = hexaco.get("honesty", 0.0)
	var hon := 0.5
	if typeof(h) in [TYPE_FLOAT, TYPE_INT] and is_finite(float(h)):
		hon = clampf((float(h) + 1.0) * 0.5, 0.0, 1.0)
	return {"sat": sat, "honesty": hon, "impulsive": Traits.flag_strength(trait_profile, "impulsive"),
		"jealous": Traits.flag_strength(trait_profile, "jealous")}


## Kdo z okolí (vzhůru, do vzdálenosti `reach`) vidí tuhle postavu – kromě ní a `other`.
func _onlookers(other: Node3D, reach: float) -> Array:
	var out: Array = []
	if world == null:
		return out
	for o in world.get_sims():
		if o == self or o == other or not is_instance_valid(o) or not o.has_method("command") or o._is_sleeping():
			continue
		if o.global_position.distance_to(global_position) <= reach:
			out.append(o)
	return out


## Krátká výměna bez následků (blokace, MP pojistka).
func _infidelity_short_reply(partner: Node3D, act: Dictionary, opener: String, reply: String, label: String, outcome: String) -> void:
	say(ActionLibrary.random_line(opener, rng).replace("(a)", Grammar.past(grammar)))
	act["label"] = label + partner.first_name()
	act["duration"] = 6.0
	act["effects"] = {}
	partner.say(ActionLibrary.random_line(reply, partner.rng).replace("(a)", Grammar.past(partner.grammar)))
	last_infidelity = {"action": String(act.get("id", "")), "target": partner.sim_name, "outcome": outcome, "p": 0.0}
	current_action = act
	target = null
	_begin_acting()


## Věrnost 0..1 postavy `s` ve vztahu s `p_name` (poctivost a spokojenost; pro šanci opětovat flirt).
static func _loyalty(s: Node3D, p_name: String) -> float:
	var tp: Dictionary = s.infidelity_profile(p_name)
	return clampf(0.55 * float(tp["honesty"]) + 0.45 * float(tp["sat"]) / 0.8, 0.0, 1.0)


## Šance, že `partner` opětuje flirt / kývne na schůzku od této postavy.
func _infidelity_p(partner: Node3D, ro) -> float:
	var pp: String = ro.partner_of(partner.sim_name) if ro != null else ""
	var taken := pp != "" and pp != sim_name
	var loyal := _loyalty(partner, pp) if taken else 0.0
	return Infidelity.flirt_p(float(partner.relationships.get(sim_name, 0.0)), partner.ledger.trust_in(sim_name),
		partner.mood.value, taken, loyal)


## Žárlivost partnera, který viděl flirt: každý to nese, žárliví víc. seen_back = flirt byl opětovaný.
func _partner_saw_flirt(p: Node3D, lover: Node3D, seen_back: bool) -> void:
	var inf = _infidelity()
	var ro = _romance()
	var t := now()
	var j := 0.35 + 0.65 * Traits.flag_strength(p.trait_profile, "jealous")
	var cfg: Dictionary = p.mental_cfg()
	p.mental.on_stressor("jealousy", (4.0 + 6.0 * j) * (1.0 if seen_back else 0.5), cfg)
	p.emotions.impulse("jealousy", sim_name, clampf(j, 0.2, 1.0))
	p.mood.add_moodlet("zarli_flirt_" + String(name), "Flirtuje s jinými: " + first_name(), "nastvany",
		-(4.0 + 8.0 * j) * (1.0 if seen_back else 0.6), 300.0)
	p.relationships[lover.sim_name] = clampf(float(p.relationships.get(lover.sim_name, 0.0)) - 3.0 * j, -100.0, 100.0)
	p.ledger.grudges[lover.sim_name] = clampf(p.ledger.grudge(lover.sim_name) + 4.0 * j, 0.0, 100.0)
	if inf != null:
		inf.notice(p.sim_name, sim_name, Infidelity.SUSP_SEEN_FLIRT * (0.5 + 0.5 * j) * (1.0 if seen_back else 0.5) * p.betrayal_suspicion_mult(),
			Infidelity.EV_SEEN_FLIRT if seen_back else 0.1, lover.sim_name, t)
	if ro != null:
		ro.note(sim_name, p.sim_name, "flirt_seen", t)
	p._detail_dirty = true
	if p.speech == "" and p.rng.randf() < 0.6 * j:
		p.say(ActionLibrary.random_line("jealous_partner", p.rng))


## „Flirtovat“. S vlastním partnerem je to milé; s někým jiným vzniká jiskra (a riziko). Kdo flirtuje,
## i když je zadaný, riskuje žárlivost partnera (pokud je u toho) a drby (pokud to vidí jiní).
func _start_flirt(partner: Node3D, act: Dictionary) -> void:
	var inf = _infidelity()
	var ro = _romance()
	var t := now()
	if inf == null:
		_abort()
		return
	# Pojistka dospělosti (i pro poškozená data): s nikým mladším 18 let se neflirtuje – akce se tiše zruší.
	if int(romance_profile().get("age", 0)) < 18 or int(partner.romance_profile().get("age", 0)) < 18:
		_abort()
		return
	var own: bool = ro != null and ro.together(sim_name, partner.sim_name)
	# MP pojistka: postava JINÉHO hráče na flirt automaticky neodpovídá (server příkaz odmítá už při zadání).
	var consent := _consent_answer(partner, act)
	if not own and consent == "" and partner.romance_owned_by_player() and _owner_peer(partner) != _owner_peer(self):
		if _npc_propose(partner, act, "flirt"):
			return
		_infidelity_short_reply(partner, act, "flirt", "flirt_brushed_off", "Flirtuje: ", "blocked")
		return
	var fits_ba := Romance.fits(romance_profile(), partner.romance_profile())
	var p := _infidelity_p(partner, ro)
	var roll := rng.randf()
	if not own:
		match consent:
			"reciprocate":
				fits_ba = true
				p = 1.0
				roll = 0.0
			"brush_off":
				fits_ba = true
				p = 0.0
				roll = 0.999999
			"uncomfortable":
				fits_ba = false
	var outcome: String = inf.resolve_flirt(sim_name, partner.sim_name, ro, fits_ba, p, roll, t)
	if not by_player:
		inf.note_ai(sim_name, "flirt", t)
	var bt: Dictionary = Infidelity.betrayals(sim_name, partner.sim_name, ro)
	last_infidelity = {"action": "flirt", "target": partner.sim_name, "outcome": outcome, "p": p,
		"betrays": bt.duplicate()}
	say(ActionLibrary.random_line("flirt", rng, true).replace("(a)", Grammar.past(grammar)), partner)
	var partner_label := ""
	match outcome:
		"own_partner":
			act["label"] = "Flirtuje s: " + partner.first_name()
			partner_label = "Flirtuje s: "
			for pr in [[self, partner], [partner, self]]:
				pr[0].add_joy_moodlet("flirt_" + String(pr[1].name), "Flirt s: " + pr[1].first_name(), "stastny", 5.0, 240.0)
		"reciprocated":
			act["label"] = "Flirtuje s: " + partner.first_name()
			partner_label = "Flirtuje s: "
			for pr in [[self, partner], [partner, self]]:
				var me: Node3D = pr[0]
				me.add_joy_moodlet("jiskra_" + String(pr[1].name), "Jiskra: " + pr[1].first_name(), "stastny", 6.0, 240.0)
				var mine := String(bt.get(me.sim_name, ""))
				if mine != "":
					# Svědomí: kdo je zadaný, cítí výčitky podle poctivosti (nikdo jiný o tom zatím neví).
					var hon := float(me.infidelity_profile(mine)["honesty"])
					me.ledger.on_hurt_other(mine, 2.0 + 4.0 * hon)
		"brushed_off":
			act["label"] = "Zkouší flirtovat s: " + partner.first_name()
			act["duration"] = 6.0
			partner_label = "Odbývá flirt od: "
			mood.add_moodlet("odbyl_" + String(partner.name), "Odbyl(a) mě: ".replace("(a)", Grammar.past(partner.grammar)) + partner.first_name(),
				"nesvuj", -3.0, 240.0)
		_:  # uncomfortable
			act["label"] = "Trapně flirtuje s: " + partner.first_name()
			act["duration"] = 6.0
			act["effects"] = {"fun": -2.0}
			partner_label = "Nepříjemný flirt od: "
			partner.mood.add_moodlet("neprijemny_flirt_" + String(name), "Nepříjemný flirt: " + first_name(), "nesvuj", -5.0, 240.0)
			partner.relationships[sim_name] = clampf(float(partner.relationships.get(sim_name, 0.0)) - 4.0, -100.0, 100.0)
			mood.add_moodlet("trapas_flirt", "Trapas", "nesvuj", -4.0, 180.0)
	# Svědci (jen flirt mimo vlastní vztah; přistižení partnera bolí každého, drby jen když je někdo zadaný).
	if outcome != "own_partner" and world != null:
		for o in _onlookers(partner, WITNESS_DIST):
			if String(bt[sim_name]) == o.sim_name:
				_partner_saw_flirt(o, partner, outcome == "reciprocated")
			elif String(bt[partner.sim_name]) == o.sim_name and outcome == "reciprocated":
				partner._partner_saw_flirt(o, self, true)
			elif world.has_method("gossip_observe"):
				if String(bt[sim_name]) != "":
					world.gossip_observe(o, self, "flirting", 1.0 if outcome == "reciprocated" else 0.6, partner)
				if String(bt[partner.sim_name]) != "" and outcome == "reciprocated":
					world.gossip_observe(o, partner, "flirting", 1.0, self)
	var partner_act: Dictionary = act.duplicate(true)
	partner_act["label"] = partner_label + first_name()
	partner.join_social(self, partner_act)
	partner.say(ActionLibrary.random_line("flirt_" + outcome, partner.rng).replace("(a)", Grammar.past(partner.grammar)))
	var warm: bool = outcome in ["own_partner", "reciprocated"]
	_social_positive = warm
	partner._social_positive = warm
	_detail_dirty = true
	partner._detail_dirty = true
	conversation.emit(self, partner, {"success": warm, "argued": false,
		"outcome": "chat" if warm else "awkward",
		"avg_mood": (mood.value + partner.mood.value) * 0.5, "complaint": "", "deescalated": false, "p": p,
		"romance": not own})
	current_action = act
	social_partner = partner
	_begin_acting()


## Následky nevěry u přistižení na místě (svědek je zrazený partner).
func _caught_by(p: Node3D, lover: Node3D, how: String) -> void:
	var inf = _infidelity()
	if inf != null:
		inf.mark_known(p.sim_name, sim_name, lover.sim_name, now())
		inf.stats["caught"] += 1
	p.say(ActionLibrary.random_line("caught", p.rng).replace("(a)", Grammar.past(grammar)))
	p.on_betrayal(self, lover, how)


## „Tajná schůzka“ (náznak, fade-to-black). Jen když je aspoň jeden z dvojice zadaný a mezi nimi je jiskra.
## Zrazený partner/ka, který/á je nablízku, je přistihne. Jiní svědci z toho mají drb.
func _start_secret_date(partner: Node3D, act: Dictionary) -> void:
	var inf = _infidelity()
	var ro = _romance()
	var t := now()
	if inf == null:
		_abort()
		return
	if int(romance_profile().get("age", 0)) < 18 or int(partner.romance_profile().get("age", 0)) < 18:
		_abort()
		return
	var block: String = inf.date_block(sim_name, partner.sim_name, ro, t)
	var consent := _consent_answer(partner, act)
	if block == "" and consent == "" and partner.romance_owned_by_player() and _owner_peer(partner) != _owner_peer(self):
		if _npc_propose(partner, act, "secret_date"):
			return
		block = "not_now"
	if block != "":
		_infidelity_short_reply(partner, act, "secret_date", "secret_date_blocked", "Navrhuje schůzku: ", block)
		return
	var fits_ba := Romance.fits(romance_profile(), partner.romance_profile())
	var p := _infidelity_p(partner, ro) * (0.4 + 0.6 * float(inf.spark(sim_name, partner.sim_name, t)))
	var roll := rng.randf()
	match consent:
		"yes":
			fits_ba = true
			p = 1.0
			roll = 0.0
		"no":
			p = 0.0
			roll = 0.999999
	var outcome: String = inf.resolve_date(sim_name, partner.sim_name, ro, fits_ba, p, roll, t)
	if not by_player:
		inf.note_ai(sim_name, "date", t)
	var bt: Dictionary = Infidelity.betrayals(sim_name, partner.sim_name, ro)
	last_infidelity = {"action": "secret_date", "target": partner.sim_name, "outcome": outcome, "p": p,
		"betrays": bt.duplicate(), "caught": false}
	say(ActionLibrary.random_line("secret_date", rng).replace("(a)", Grammar.past(grammar)))
	var partner_act: Dictionary = act.duplicate(true)
	if outcome != "yes":
		act["label"] = "Navrhuje schůzku: " + partner.first_name()
		act["duration"] = 8.0
		act["effects"] = {"fun": -3.0}
		mood.add_moodlet("odmitl_schuzku_" + String(partner.name),
			"Odmítl(a) mě: ".replace("(a)", Grammar.past(partner.grammar)) + partner.first_name(), "smutny", -6.0, 360.0)
		_on_rejection_cue("real", partner)
		partner_act["label"] = "Odmítá schůzku s: " + first_name()
		partner_act["duration"] = 8.0
		partner_act["effects"] = {}
		partner.join_social(self, partner_act)
		partner.say(ActionLibrary.random_line("secret_date_no", partner.rng).replace("(a)", Grammar.past(partner.grammar)))
		_social_positive = false
		partner._social_positive = false
		_detail_dirty = true
		partner._detail_dirty = true
		conversation.emit(self, partner, {"success": false, "argued": false, "outcome": "awkward",
			"avg_mood": (mood.value + partner.mood.value) * 0.5, "complaint": "", "deescalated": false, "p": p,
			"romance": true})
		current_action = act
		social_partner = partner
		_begin_acting()
		return
	# Přijato: obě strany to táhne, kdo je zadaný, toho hryže svědomí (podle poctivosti).
	act["label"] = "Tajná schůzka s: " + partner.first_name()
	partner_act["label"] = "Tajná schůzka s: " + first_name()
	for pr in [[self, partner], [partner, self]]:
		var me: Node3D = pr[0]
		var other: Node3D = pr[1]
		me.add_joy_moodlet("tajne_" + String(other.name), "Tajně s: " + other.first_name(), "stastny", 7.0, 360.0)
		var mine := String(bt.get(me.sim_name, ""))
		if mine != "":
			var hon := float(me.infidelity_profile(mine)["honesty"])
			me.ledger.on_hurt_other(mine, 3.0 + 9.0 * hon)
			me.mood.add_moodlet("vycitky_" + String(other.name), "Výčitky", "nesvuj", -(2.0 + 7.0 * hon), 720.0)
			me.mental.on_stressor("secret", 1.0 + 3.0 * hon, me.mental_cfg())
			# Změny chování si partner/ka časem všimne (vymlouvání, pozdní příchody, telefon).
			var pn := _sim_by_name(mine)
			var jl := Traits.flag_strength(pn.trait_profile, "jealous") if pn != null else 0.0
			inf.notice(mine, me.sim_name, Infidelity.SUSP_BEHAVIOR * (0.6 + 0.8 * jl) * (pn.betrayal_suspicion_mult() if pn != null else 1.0), 0.02, "", t)
		me._detail_dirty = true
	partner.join_social(self, partner_act)
	partner.say(ActionLibrary.random_line("secret_date_yes", partner.rng).replace("(a)", Grammar.past(partner.grammar)))
	_social_positive = true
	partner._social_positive = true
	# Svědci: zrazený partner/ka na doslech = přistižení; ostatní z toho mají drb.
	var caught := false
	for o in _onlookers(partner, WITNESS_DIST * 0.6):
		if String(bt[sim_name]) == o.sim_name:
			_caught_by(o, partner, "caught")
			caught = true
		elif String(bt[partner.sim_name]) == o.sim_name:
			partner._caught_by(o, self, "caught")
			caught = true
		elif world != null and world.has_method("gossip_observe"):
			for cheater in [self, partner]:
				if String(bt[cheater.sim_name]) != "":
					world.gossip_observe(o, cheater, "cheating", 1.0, partner if cheater == self else self)
	last_infidelity["caught"] = caught
	if caught:
		act["label"] = "Přistižen(a) s: ".replace("(a)", Grammar.past(grammar)) + partner.first_name()
		act["duration"] = 10.0
		act["effects"] = {"fun": -8.0}
		partner.current_action["label"] = "Přistižen(a) s: ".replace("(a)", Grammar.past(partner.grammar)) + first_name()
		partner.current_action["duration"] = 10.0
	_detail_dirty = true
	partner._detail_dirty = true
	# Bez „rozhovoru“ do statistik domácnosti: schůzka není hádka ani běžný hovor (romance = true → stav se
	# nemění; cold war: neutrální „chat“ jen mezi milenci).
	conversation.emit(self, partner, {"success": true, "argued": false, "outcome": "chat",
		"avg_mood": (mood.value + partner.mood.value) * 0.5, "complaint": "", "deescalated": false, "p": p,
		"romance": true})
	current_action = act
	social_partner = partner
	_begin_acting()


## Intimní chvíle (fade-to-black) dokončena: pokud je někdo z dvojice zadaný jinde, je to nevěra.
## Žádné sexuální podrobnosti se nikam nezapisují (ani do replikovaných vzpomínek, ani do drbů).
func _infidelity_after_intimacy(partner: Node3D) -> void:
	var inf = _infidelity()
	var ro = _romance()
	if inf == null or partner == null or not is_instance_valid(partner):
		return
	var t := now()
	var bt: Dictionary = inf.note_intimacy(sim_name, partner.sim_name, ro, t)
	if bt.is_empty():
		return
	for me in [self, partner]:
		var mine := String(bt.get(me.sim_name, ""))
		if mine == "":
			continue
		var hon := float(me.infidelity_profile(mine)["honesty"])
		me.ledger.on_hurt_other(mine, 4.0 + 10.0 * hon)
		var pn := _sim_by_name(mine)
		var jl := Traits.flag_strength(pn.trait_profile, "jealous") if pn != null else 0.0
		inf.notice(mine, me.sim_name, Infidelity.SUSP_BEHAVIOR * (0.6 + 0.8 * jl) * (pn.betrayal_suspicion_mult() if pn != null else 1.0), 0.02, "", t)
	for o in _onlookers(partner, WITNESS_DIST * 0.6):
		if String(bt.get(sim_name, "")) == o.sim_name:
			_caught_by(o, partner, "caught")
		elif String(bt.get(partner.sim_name, "")) == o.sim_name:
			partner._caught_by(o, self, "caught")


## Tahle postava (zrazený partner/ka) se dozvěděla o nevěře `cheater` s `lover`.
## how: "caught" (přistižení), "confess" (přiznání), "caught_lying" (usvědčení ze lži).
## Trvalé následky: důvěra, zášť, spokojenost ve vztahu, dusno doma, stres a odmítnutí. Rozchod
## nevynucuje – rozhodne hráč, nebo AI podle (teď nízké) spokojenosti.
func on_betrayal(cheater: Node3D, lover: Node3D, how: String) -> void:
	var inf = _infidelity()
	var ro = _romance()
	var t := now()
	var dates := 1
	if inf != null and lover != null:
		dates = maxi(1, int(inf.affair_dates(cheater.sim_name, lover.sim_name)))
	var sev := clampf(0.6 + 0.1 * float(dates), 0.6, 1.0) * (1.15 if how in ["caught", "caught_lying"] else 0.85)
	var cfg := mental_cfg()
	mental.on_stressor("betrayal", 18.0 * sev * Traits.mult_param(trait_profile, "stress_gain"), cfg)
	_on_rejection_cue("real", cheater)
	emotions.impulse("rejection_real", cheater.sim_name, clampf(sev, 0.2, 1.0))
	_betrayal_open(cheater, lover, sev)
	trauma_cue("betrayal", 0.8, cheater)
	# Přistižení na vlastní oči může zanechat stopu – i s místem, kde se to stalo (5. 12. 2026).
	if how == "caught":
		trauma_acquire("rozchod", 0.75 * sev, cheater)
	mood.remove_moodlet("rande_" + String(cheater.name))
	mood.remove_moodlet("spolu_vazne_" + String(cheater.name))
	mood.add_moodlet("zrada_" + String(cheater.name),
		"Podvedl(a) mě: ".replace("(a)", Grammar.past(cheater.grammar)) + cheater.first_name(), "nastvany",
		-(14.0 + 14.0 * sev), 1440.0 * (2.0 + 3.0 * sev))
	relationships[cheater.sim_name] = clampf(float(relationships.get(cheater.sim_name, 0.0)) - (15.0 + 25.0 * sev), -100.0, 100.0)
	ledger.on_hurt_by(cheater.sim_name, 30.0 + 30.0 * sev, t)
	ledger.record_trust(cheater.sim_name, "hurt", -20.0)
	if how == "caught_lying":
		ledger.record_trust(cheater.sim_name, "hurt", -10.0)  # lež do očí bere důvěru navíc
	remember_social(cheater, "trust_breach", clampf(sev, 0.1, 1.0), "self", "intended", "", lover)
	remember(("%s mě podvedl(a)" % cheater.sim_name).replace("(a)", Grammar.past(cheater.grammar)))
	if lover != null and is_instance_valid(lover):
		relationships[lover.sim_name] = clampf(float(relationships.get(lover.sim_name, 0.0)) - (10.0 + 15.0 * sev), -100.0, 100.0)
		ledger.grudges[lover.sim_name] = clampf(ledger.grudge(lover.sim_name) + 20.0 * sev, 0.0, 100.0)
		lover.mood.add_moodlet("prasklo_" + String(name), "Prasklo to", "nesvuj", -5.0, 720.0)
		# Milenec/milenka partnera je od teď sok v lásce (Rivalry; soukromé, jen autorita).
		var rv_b = _rivalry()
		if rv_b != null:
			rv_b.on_lover_revealed(sim_name, lover.sim_name, t)
		lover._detail_dirty = true
	if ro != null:
		ro.note(cheater.sim_name, sim_name, "betrayal", t)
	var cw = _cold_war()
	if cw != null:
		cw.note(cheater.sim_name, sim_name, "betrayal", t)
	# Nevěrník/nevěrnice: vina podle poctivosti, stud, strach z toho, co bude.
	var hon := float(cheater.infidelity_profile(sim_name)["honesty"])
	cheater.ledger.on_hurt_other(sim_name, 10.0 + 20.0 * hon)
	cheater.mood.add_moodlet("prasklo_" + String(name), "Prasklo to", "nesvuj", -(6.0 + 8.0 * hon), 1440.0)
	cheater.mental.on_stressor("exposed", 6.0 + 6.0 * hon, cheater.mental_cfg())
	cheater._detail_dirty = true
	say(ActionLibrary.random_line("betrayed", rng).replace("(a)", Grammar.past(cheater.grammar)))
	# Zrazený o tom může mluvit dál (vlastní svědectví → drb s plnou vírou).
	if world != null and world.has_method("gossip_observe"):
		world.gossip_observe(self, cheater, "cheating", 1.2, lover)
	last_infidelity = {"action": "betrayed", "target": cheater.sim_name, "outcome": how, "dates": dates, "sev": sev}
	_detail_dirty = true


## „Konfrontovat kvůli nevěře“ (jen s vlastním partnerem/partnerkou). Odpověď závisí na tom, zda je co
## skrývat, na poctivosti, vině a důkazech. Bezdůvodná žárlivá scéna druhého zraní.
func _start_confront_cheating(partner: Node3D, act: Dictionary) -> void:
	var inf = _infidelity()
	var ro = _romance()
	var t := now()
	if inf == null:
		_abort()
		return
	var block: String = inf.confront_block(sim_name, partner.sim_name, ro, t)
	if block != "":
		var reply := "confront_not_partners" if block == "not_partners" else "confront_denied"
		_infidelity_short_reply(partner, act, "confront_cheating", reply, "Konfrontuje: ", block)
		return
	var tp: Dictionary = partner.infidelity_profile(sim_name)
	var res: Dictionary = inf.resolve_confront(sim_name, partner.sim_name, float(tp["honesty"]),
		clampf(partner.ledger.guilt_of(sim_name) / 100.0, 0.0, 1.0), partner.rng.randf(), t)
	var outcome := String(res["outcome"])
	last_infidelity = {"action": "confront_cheating", "target": partner.sim_name, "outcome": outcome,
		"lover": String(res["lover"]), "evidence": float(res["evidence"])}
	say(ActionLibrary.random_line("confront_cheating", rng, true).replace("(a)", Grammar.past(partner.grammar)), partner)
	partner.say(ActionLibrary.random_line("confront_" + outcome, partner.rng).replace("(a)", Grammar.past(partner.grammar)))
	act["label"] = "Konfrontuje kvůli nevěře: " + partner.first_name()
	var partner_act: Dictionary = act.duplicate(true)
	partner_act["label"] = "Čelí obvinění z nevěry: " + first_name()
	partner.join_social(self, partner_act)
	var argued := false
	match outcome:
		"confess", "caught_lying":
			var lover := _sim_by_name(String(res["lover"]))
			on_betrayal(partner, lover, outcome)
			if outcome == "caught_lying":
				relationships[partner.sim_name] = clampf(float(relationships.get(partner.sim_name, 0.0)) - 8.0, -100.0, 100.0)
			argued = outcome == "caught_lying" or rng.randf() > deescalation_chance(partner)
		"denied":
			mood.add_moodlet("zapira_" + String(partner.name), "Zapírá?", "nesvuj", -4.0, 360.0)
			partner.mood.add_moodlet("vyslychani_" + String(name), "Vyslýchá mě", "nesvuj", -3.0, 240.0)
		_:  # innocent – žárlivá scéna bez důvodu
			partner.ledger.on_hurt_by(sim_name, 10.0, t)
			partner.relationships[sim_name] = clampf(float(partner.relationships.get(sim_name, 0.0)) - 6.0, -100.0, 100.0)
			partner.mood.add_moodlet("zarliva_scena_" + String(name), "Žárlivá scéna", "nastvany", -6.0, 480.0)
			partner.remember_social(self, "grievance", 0.35, "self", "intended")
			mood.add_moodlet("prehnal_" + String(partner.name), "Možná jsem to přehnal(a)".replace("(a)", Grammar.past(grammar)),
				"nesvuj", -3.0, 360.0)
			if ro != null:
				ro.note(sim_name, partner.sim_name, "false_accusation", t)
			argued = rng.randf() > deescalation_chance(partner) + 0.3
	if argued:
		_social_outcome(partner, -rng.randf_range(6.0, 12.0), "argue")
	_social_positive = false
	partner._social_positive = false
	_detail_dirty = true
	partner._detail_dirty = true
	conversation.emit(self, partner, {"success": false, "argued": argued,
		"outcome": "argue" if argued else "awkward",
		"avg_mood": (mood.value + partner.mood.value) * 0.5, "complaint": "", "deescalated": false, "p": 0.0,
		"romance": true})
	current_action = act
	social_partner = partner
	_begin_acting()


# ---------------------------------------------------------------- C5-fin: oblečení podle situace

## První nastavení po vytvoření postavy (po obnově ze save se stav nepřepisuje).
func _outfit_init() -> void:
	outfit.ensure(OutfitSituation.base_from_look(look))
	_outfit_apply()


## Promítne aktivní sadu do replikované vlastnosti a vizuálu (vizuál ji drží i při živé úpravě vzhledu).
func _outfit_apply() -> void:
	net_outfit = outfit.active
	if visual != null and is_instance_valid(visual) and visual.has_method("set_outfit"):
		visual.set_outfit(outfit.active)


## Šance, že postava dnes ráno zůstane v pyžamu: symptom deprese (ztráta energie, zátěž), ne povaha ani
## identita. Bez tématu duševního zdraví (nastavení obsahu) vždy 0.
func outfit_stuck_chance() -> float:
	if mental == null or not bool(mental_cfg().get("conditions", true)):
		return 0.0
	var dep = mental.get("dep")
	if dep == null:
		return 0.0
	var c: float = 0.9 * maxf(0.0, 0.85 - float(dep.vigour)) + 0.5 * maxf(0.0, float(dep.burden) - 0.45)
	return clampf(c, 0.0, OutfitSituation.STUCK_MAX)


## Deterministický „hod“ pro ranní převlékání (nebere čísla z RNG postavy – jinak by se posunuly všechny
## pozdější náhodné volby a s nimi uložené referenční běhy simulace).
func _outfit_roll(day: int) -> float:
	# hash() řetězce nemá rovnoměrné nízké bity → promíchat přes PCG (rand_from_seed), stejné na všech strojích.
	# Klíčem je trvalé uid postavy (veřejný snapshot), ne jméno uzlu – to se může lišit mezi savy a peery.
	var key := String(look.get("uid", "")) if typeof(look.get("uid", "")) == TYPE_STRING and String(look.get("uid", "")) != "" else String(name)
	return float(rand_from_seed(hash("%s:outfit:%d" % [key, day]))[0] & 0xFFFFFF) / 16777215.0


func _outfit_on_action_start() -> void:
	if _clock == null:
		return
	outfit.set_base(OutfitSituation.base_from_look(look))
	var day: int = _clock.get_day()
	var stuck_chance := 0.0
	if outfit.active == "spani" and OutfitSituation.need_for(current_action) == "":
		stuck_chance = outfit_stuck_chance()
	var res: Dictionary = outfit.on_action_start(current_action, _clock.get_hour(), day, stuck_chance, _outfit_roll(day))
	if bool(res.get("stuck", false)):
		mood.add_moodlet("v_pyzamu", "Nemá sílu se převléknout", "sklesly", -2.0, 360.0)
		_detail_dirty = true
	if bool(res.get("changed", false)):
		_outfit_apply()
		_detail_dirty = true


## Dokončené ruční převlečení (dress_*) nebo návrat k oblékání podle situace (dress_auto).
func _outfit_manual_finished(id: String) -> void:
	var day: int = _clock.get_day() if _clock != null else 0
	var was_stuck: bool = outfit.is_stuck(day)
	var before: String = outfit.active
	if id == OutfitSituation.AUTO_ACTION:
		outfit.clear_manual(_clock.get_hour() if _clock != null else 12)
	else:
		outfit.set_manual(String(OutfitSituation.MANUAL_ACTIONS.get(id, "")))
		# Převléknout se z pyžama v den, kdy to nešlo, je malé vítězství (žádná odměna za „správné“ oblečení).
		if was_stuck and outfit.active != "spani":
			mood.add_moodlet("prevleceni", "Aspoň převlečení se dnes povedlo", "spokojeny", 2.0, 180.0)
	if outfit.active != before:
		_outfit_apply()
	_detail_dirty = true


## Editor (živá úprava postavy) změnil vzhled: možná i výchozí sadu oblečení.
func outfit_look_changed() -> void:
	outfit.set_base(OutfitSituation.base_from_look(look))
	_outfit_apply()


## Uložený stav převlékání (GameSave). Neplatná data → postava začne ve výchozí sadě; vrací, zda šlo načíst.
func restore_outfit(d: Variant) -> bool:
	var ok: bool = outfit.from_dict(d)
	if not ok:
		outfit = OutfitSituation.new()
		outfit.ensure(OutfitSituation.base_from_look(look))
	_outfit_apply()
	return ok

# ---------------------------------------------------------------- (a) Tělo podle života (BodyDrift)

## Nastavení „Tělo se mění podle života“ – simulace, platí nastavení autority (offline / server).
func body_change_enabled() -> bool:
	var gs := get_node_or_null("/root/GameSettings") if is_inside_tree() else null
	return gs == null or bool(gs.get_value("body_change"))


## Konec dne: BodyDrift vyhodnotí den (pohyb, jídlo bez hladu, alkohol, spánek, stres) a posune stavbu.
func _body_day() -> void:
	var b: Variant = look.get("body", {})
	var age: float = float((b as Dictionary).get("age", 30)) if typeof(b) == TYPE_DICTIONARY else 30.0
	var alcohol: int = psy.subs.uses_today("alcohol", now()) if psy != null and psy.subs != null else 0
	body_drift.end_day({"enabled": body_change_enabled(), "age": age, "alcohol": alcohol,
		"eating_guard": psy != null and psy.eating != null and psy.eating.active()})
	_body_apply()


## Promítne veřejný posun do replikované vlastnosti a vizuálu. Vypnuté nastavení = postava jako z editoru.
func _body_apply() -> void:
	net_body = body_drift.public_offset() if body_change_enabled() else Vector2i.ZERO
	if visual != null and is_instance_valid(visual) and visual.has_method("set_body_offset"):
		visual.set_body_offset(net_body)
	_detail_dirty = true


## Přepnutí „Tělo se mění podle života“ se projeví hned (vizuál i net_body), ne až další den.
func _on_body_setting_changed(key: String) -> void:
	if key == "body_change":
		_body_apply()


## Obnova ze savu (strict); vadná data nebo starší save → výchozí stavba (posun 0).
func restore_body(d: Variant) -> bool:
	var ok: bool = body_drift.from_dict(d)
	_body_apply()
	return ok

# ---------------------------------------------------------------- C7c: identita v řeči a aspirace

func _apply_identity_names(ident) -> void:
	var nm: Dictionary = IdentitySpeech.names_from_identity(ident)
	if String(nm["first"]) != "":
		given_name = String(nm["first"])
	nickname = String(nm["nick"])


## Jak tahle postava oslovuje postavu `other` ({} = neznámý adresát). Přezdívka jen při vztahu ≥ NICKNAME_CLOSENESS.
func address_for(other) -> Dictionary:
	if other == null or not is_instance_valid(other) or other == self:
		return {}
	var first: String = String(other.first_name()) if other.has_method("first_name") else ""
	var nick_v = other.get("nickname")
	var nick: String = String(nick_v) if typeof(nick_v) == TYPE_STRING else ""
	var closeness := float(relationships.get(String(other.get("sim_name")), 0.0))
	return IdentitySpeech.addressee(IdentitySpeech.address_name(first, nick, closeness), other.get("grammar"))


## Násobič užitku z aspirací (UtilityPlanner). Bez aspirací 1,0.
func aspiration_action_weight(a: Dictionary) -> float:
	return AspirationGoals.action_weight(aspirations, a)


## Ctižádost v práci pro CareerHooks.ai_choice (0..1).
func aspiration_career_drive() -> float:
	return AspirationGoals.career_drive(aspirations)


func _aspiration_day(day: int) -> void:
	var res: Dictionary = aspiration.on_day(aspirations, day)
	if bool(res.get("drift", false)):
		var ml: Array = AspirationGoals.DRIFT_MOODLET
		mood.add_moodlet("aspirace_drift", "Kam to všechno vede?", String(ml[0]), float(ml[1]), float(ml[2]))
		_detail_dirty = true


func _aspiration_finished(id: String) -> void:
	if aspirations.is_empty() or id == "" or _clock == null:
		return
	var a: Dictionary = ActionLibrary.get_action(id)
	if a.is_empty():
		return
	var tags: Array = a.get("tags", [])
	var positive: bool = _social_positive if tags.has("social") else true
	var done: Array = aspiration.on_finish(aspirations, id, tags, positive, _clock.get_day())
	for asp in done:
		var ml: Array = AspirationGoals.FULFIL_MOODLET
		add_joy_moodlet("aspirace_" + String(asp), "Žiju podle sebe: " + AspirationGoals.label(String(asp)), String(ml[0]), float(ml[1]), float(ml[2]))
		mood.remove_moodlet("aspirace_drift")
		_detail_dirty = true


## Obnova denního stavu aspirací ze savu (strict); vadná data → false a čerstvý stav.
func restore_aspiration(d) -> bool:
	if aspiration.from_dict(d):
		return true
	aspiration = AspirationGoals.new()
	return false

# ---------------------------------------------------------------- (g) kronika života a deník

## Dokončené činnosti, které se zapíšou do kroniky dne: [věta, druh, obsahový štítek ("" = vždy)].
const CHRONICLE_ACTIONS := {
	"drink": ["Dal(a) jsem si pivo na nervy.", "drinking", "addiction"],
	"gamble": ["Sázel(a) jsem online.", "gambling_session", "addiction"],
	"work_shift": ["Odpracoval(a) jsem směnu.", "work_shift", ""],
	"work_hard": ["V práci jsem makal(a) naplno.", "work_shift", ""],
	"work_slack": ["V práci jsem se flákal(a).", "work_shift", ""],
	"work_scheme": ["V práci jsem kul(a) pikle.", "work_conflict", ""],
	"therapy_session": ["Byl(a) jsem na terapii.", "therapy_session", ""],
	"crisis_center": ["Byl(a) jsem na krizovém centru.", "therapy_session", "mental_health"],
	"hustle_cash_job": ["Dělal(a) jsem fušku načerno.", "hustle", ""],
	"hustle_fence": ["Překupoval(a) jsem kradené věci.", "hustle", ""],
	"hustle_shoplift": ["Kradl(a) jsem v obchodě.", "hustle", ""],
}


## Zapíše událost do kroniky (text už je v rodě postavy).
func _chronicle_note(text: String, meta: Dictionary = {}) -> void:
	if _clock == null:
		return
	chronicle.record(_clock.get_day(), int(fmod(_clock.total_minutes, 1440.0)), text, meta)
	_detail_dirty = true


func _chronicle_action(id: String) -> void:
	if id == "journal":
		write_diary()
		return
	if not CHRONICLE_ACTIONS.has(id):
		return
	var c: Array = CHRONICLE_ACTIONS[id]
	if String(c[2]) != "" and not content_allowed(String(c[2])):
		return
	_chronicle_note(gendered(String(c[0])), {"kind": String(c[1])})


## Napíše zápis do deníku z událostí dne (akce „Píše si deník“). Deterministické: semínko ze jména, dne a pořadí.
func write_diary() -> Dictionary:
	if _clock == null:
		return {}
	var d: int = _clock.get_day()
	var cfg := mental_cfg()
	var opts := {"seed": hash([sim_name, d, chronicle.times_written(d)]), "allow_sensitive": content_allowed("sh_ed"),
		"conditions": bool(cfg.get("conditions", true)), "mood": float(mood.value)}
	var text := gendered(DiaryWriter.compose(chronicle, d, _mind_detail(), opts))
	var e: Dictionary = chronicle.write_entry(d, text)
	_detail_dirty = true
	return e


## Obnova kroniky ze savu (strict); vadná data → false a prázdná kronika.
func restore_chronicle(d) -> bool:
	if chronicle.from_dict(d):
		return true
	chronicle = LifeChronicle.new()
	return false
