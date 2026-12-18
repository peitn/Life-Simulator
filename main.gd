extends Node3D
## Life Simulator – hlavní scéna. Postaví parcelu, postavy, kameru, HUD a denní cyklus
## a spustí síťovou relaci (offline / host / dedikovaný server / klient).
##
## Argumenty (za `--`):
##   --test [dny]            headless simulace offline + statistiky
##   --host [port]           listen server (hraješ a ostatní se připojují)
##   --server [port]         dedikovaný server bez lokálního hráče
##   --join adresa[:port]    připojení ke serveru
##   --name Jméno            jméno hráče
##   --character KÓD         vlastní postava (sdílecí kód LSC1… z editoru)
##   --no-menu               spustit rovnou offline hru bez hlavního menu
## Okno bez argumentů otevře hlavní menu (scenes/main_menu.tscn); menu sestaví `launch_config`.
## Testy mohou místo argumentů nastavit `net_config` před přidáním do stromu.

const SimAgent := preload("res://scripts/sim/sim_agent.gd")
const SimPuppet := preload("res://scripts/sim/sim_puppet.gd")
const WorldBuilder := preload("res://scripts/world/world_builder.gd")
const LotGrid := preload("res://scripts/world/lot_grid.gd")
const LotFurnisher := preload("res://scripts/world/lot_furnisher.gd")
const BuyMode := preload("res://scripts/ui/buy_mode.gd")
const DayNight := preload("res://scripts/world/day_night.gd")
const CameraRig := preload("res://scripts/world/camera_rig.gd")
const WallCutaway := preload("res://scripts/world/wall_cutaway.gd")
const WorldInteractionPicker := preload("res://scripts/ui/world_interaction_picker.gd")
const Hud := preload("res://scripts/ui/hud.gd")
const NetSession := preload("res://scripts/net/net_session.gd")
const Protocol := preload("res://scripts/net/net_protocol.gd")
const ServerRulesScript := preload("res://scripts/net/server_rules.gd")
const Needs := preload("res://scripts/sim/needs.gd")
const Mood := preload("res://scripts/sim/mood.gd")
const Traits := preload("res://scripts/sim/traits.gd")
const SettingsMenu := preload("res://scripts/ui/settings_menu.gd")
const PsycheFX := preload("res://scripts/world/psyche_fx.gd")
const AssetLibrary := preload("res://scripts/assets/asset_library.gd")
const Schema := preload("res://scripts/character/character_schema.gd")
const Validator := preload("res://scripts/character/character_validator.gd")
const CharacterData := preload("res://scripts/character/character_data.gd")
const CharacterCodec := preload("res://scripts/character/character_codec.gd")
const HouseholdDynamics := preload("res://scripts/sim/household_dynamics.gd")
const CareerHooks := preload("res://scripts/sim/career_hooks.gd")
const CareerComebackScript := preload("res://scripts/sim/career_comeback.gd")
const CareerScript := preload("res://scripts/sim/career.gd")
const BillsHooks := preload("res://scripts/sim/bills_hooks.gd")
const PrivacyHooks := preload("res://scripts/sim/privacy_hooks.gd")
const BillsScript := preload("res://scripts/sim/household_bills.gd")
const GamblingHooks := preload("res://scripts/sim/gambling_hooks.gd")
const GamblingScript := preload("res://scripts/sim/gambling.gd")
const HustleHooks := preload("res://scripts/sim/hustle_hooks.gd")
const HustleScript := preload("res://scripts/sim/hustle.gd")
const PubHooks := preload("res://scripts/sim/pub_hooks.gd")
const TherapyHooks := preload("res://scripts/sim/therapy_hooks.gd")
const DisclosureHooks := preload("res://scripts/sim/disclosure_hooks.gd")
const SeenStruggleHooks := preload("res://scripts/sim/seen_struggle_hooks.gd")
const TerritoryHooks := preload("res://scripts/sim/territory_hooks.gd")
const ChapterEchoHooks := preload("res://scripts/sim/chapter_echo_hooks.gd")
const LearnedSilenceHooks := preload("res://scripts/sim/learned_silence_hooks.gd")
const ClinicSecretHooks := preload("res://scripts/sim/clinic_secret_hooks.gd")
const GossipNetwork := preload("res://scripts/sim/gossip_network.gd")
const EconomyBridge := preload("res://scripts/sim/economy_bridge.gd")
const Rivalry := preload("res://scripts/sim/rivalry.gd")
const RomanceScript := preload("res://scripts/sim/romance.gd")
const InfidelityScript := preload("res://scripts/sim/infidelity.gd")
const Gossip_G := preload("res://scripts/core/grammar_cs.gd")
const SaveGame := preload("res://scripts/save/game_save.gd")
const SavePaths := preload("res://scripts/save/save_paths.gd")
const ClothingWardrobe := preload("res://scripts/assets/clothing_wardrobe.gd")
const SimVisualScript := preload("res://scripts/sim/sim_visual.gd")
const HairRigScript := preload("res://scripts/assets/hair_rig.gd")

## Startovní domácnost jako CharacterData (v2; jen pole odlišná od výchozích hodnot schématu;
## zbytek doplní validátor). Vzhled je explicitní – žádné odvozování ze jména ani z rodu.
## Skupina `mind` (predispozice) je SOUKROMÁ: nejde do spawn dat klientům, nastaví se jen na serveru.
const HOUSEHOLD := [
	{"uid": "a11ce0000000000a",
		"identity": {"first_name": "Jana", "last_name": "Nováková", "grammar": "f", "gender_identity": "zena",
			"attracted_to": ["muzi"]},
		"body": {"height_cm": 167.0, "age": 34, "frame": 0.42, "body_fat": 0.34, "muscle": 0.3, "shoulders": 0.42,
			"bust": 0.55, "waist": 0.45, "hips": 0.6},
		"face": {"head_width": -0.2, "cheekbones": 0.35, "cheeks_fullness": 0.25, "eye_size": 0.3, "eye_tilt": 0.2,
			"nose_length": -0.2, "nose_tip": 0.3, "nose_tip_angle": 0.4, "jaw_width": -0.3, "chin_length": -0.1,
			"lip_upper": 0.25, "lip_lower": 0.4, "mouth_width": 0.1, "brow_height": 0.2, "asym_eyes": 0.25, "asym_mouth": -0.2},
		"skin": {"tone": 0.2, "undertone": 0.15, "redness": 0.35, "freckles": 0.2},
		"hair": {"style": "dlouhe_vlnite", "melanin": 0.55, "red": 0.35},
		"eyes": {"iris": 0.45},
		"makeup": {"eyeliner": 0.3, "lipstick": 0.4},
		"clothing": {"bezne": {"top": "halenka", "bottom": "dziny", "shoes": "kozacky", "top_color": "#d94d59", "bottom_color": "#3a4250"}},
		"voice": {"pitch": 0.35, "tempo": 0.3},
		"personality": {"traits": ["spolecensky", "gurman", "zarlivy"], "aspirations": ["rodina"]},
		"story": {"family": "jeden_rodic", "childhood": "chaoticke", "past_work": ["gastro"], "hometown": "Most"},
		"mind": {"predispositions": {"depression": 0.5}, "morning_worse": true}},
	{"uid": "b0b0000000000b0b",
		"identity": {"first_name": "Petr", "last_name": "Dvořák", "grammar": "m", "gender_identity": "muz",
			"attracted_to": ["zeny"]},
		"body": {"height_cm": 181.0, "age": 41, "frame": 0.62, "body_fat": 0.42, "muscle": 0.32, "shoulders": 0.64,
			"bust": 0.06, "waist": 0.58, "hips": 0.45, "head_size": 0.2},
		"face": {"head_width": 0.3, "brow_ridge": 0.5, "forehead_slope": 0.35, "eyelid_hood": 0.45, "eye_depth": 0.4,
			"nose_length": 0.4, "nose_bridge": 0.6, "nose_width": 0.3, "jaw_width": 0.5, "jaw_angle": 0.35,
			"chin_width": 0.3, "chin_cleft": 0.4, "ear_size": 0.3, "ear_angle": 0.25, "neck_width": 0.4,
			"asym_jaw": 0.35, "asym_mouth": 0.3},
		"skin": {"tone": 0.5, "undertone": 0.35, "redness": 0.4, "weathering": 0.3},
		"hair": {"style": "kratke", "melanin": 0.9, "grey": 0.25, "hairline": 0.4, "facial": "strniste"},
		"eyes": {"iris": 0.85},
		"clothing": {"bezne": {"top": "mikina", "bottom": "teplaky", "shoes": "tenisky", "top_color": "#4073bf", "bottom_color": "#2b2f33"}},
		"voice": {"pitch": -0.5, "timbre": -0.3, "roughness": 0.45},
		"personality": {"traits": ["lenoch", "brucoun", "vznetlivy"], "aspirations": ["klid"]},
		"story": {"family": "oba_rodice", "childhood": "prisne", "past_work": ["sklad", "doprava"], "hometown": "Kladno"}},
	{"uid": "e115ca0000000e11",
		"identity": {"first_name": "Eliška", "last_name": "Malá", "grammar": "f", "gender_identity": "zena",
			"attracted_to": ["zeny", "muzi"]},
		"body": {"height_cm": 163.0, "age": 27, "frame": 0.38, "body_fat": 0.22, "muscle": 0.5, "shoulders": 0.45,
			"bust": 0.4, "waist": 0.38, "hips": 0.52, "leg_length": 0.58, "head_size": -0.15},
		"face": {"head_height": 0.2, "forehead_slope": -0.3, "eye_size": 0.45, "eye_distance": 0.2, "nose_width": 0.45,
			"nose_bridge": -0.3, "nose_tip": 0.25, "cheekbones": 0.55, "lip_upper": 0.55, "lip_lower": 0.6,
			"chin_length": 0.2, "jaw_width": -0.15, "philtrum": 0.3, "ear_size": -0.2, "asym_eyes": -0.3, "asym_jaw": -0.2},
		"skin": {"tone": 0.82, "undertone": 0.25, "redness": 0.25, "moles": 0.2},
		"hair": {"style": "copanky", "melanin": 0.97, "red": 0.05},
		"eyes": {"iris": 0.95},
		"aids": {"glasses": "kulate"},
		"clothing": {"bezne": {"top": "tricko", "bottom": "leginy", "shoes": "tenisky", "top_color": "#4da666", "bottom_color": "#23262b"}},
		"voice": {"pitch": 0.15, "tempo": 0.45},
		"personality": {"traits": ["aktivni", "knihomol", "uzkostlivy"], "aspirations": ["kariera", "nezavislost"]},
		"story": {"family": "oba_rodice", "childhood": "stehovani", "past_work": ["studium", "it"], "hometown": "Ostrava"},
		"mind": {"predispositions": {"anxiety": 0.6}}},
]
const EIGHT_HOUSEHOLD_FILE := "res://data/households/extreme_young_adults8.json"
## Existing three-resident baseline is retained for headless regression fixtures.
## Visual desktop/web launches now use this fictional eight-resident scenario.
const HOUSEHOLD_POS := [Vector3(-1.0, 0, 1.0), Vector3(1.5, 0, 0.5), Vector3(0.0, 0, -1.5),
	Vector3(7.9, 0, -0.6), Vector3(11.1, 0, -0.6), Vector3(14.3, 0, -0.6),
	Vector3(17.2, 0, -0.6), Vector3(18.35, 0, -0.6)]
## Kde se objeví postava, se kterou se hráč připojí (u vchodu).
const ARRIVAL_POS := Vector3(2.5, 0, 3.5)

## {"mode": "offline"|"host"|"server"|"client", "port": int, "address": String,
##  "name": String, "character": String (kód LSC1…), "clock": Node, "audio": bool, "hud": bool,
##  "camera": bool, "visuals": bool}
var net_config := {}
## H4a: konfigurace „Znovu připojit“ přežije reload scény (jen v paměti procesu; token se nikdy
## neukládá na disk). Spotřebuje ji první _ready() bez net_config.
static var _resume_config := {}
## C8: spouštěcí konfigurace z hlavního menu (stejný formát jako net_config, ale se VÝCHOZÍMI hodnotami
## skutečné hry – autosave, perzistence serveru, kariéry …). Spotřebuje ji první _ready() bez net_config.
static var launch_config := {}
## C8: okno bez argumentů přesměruje do hlavního menu. Nástroje/testy mohou vypnout.
static var menu_enabled := true
const MENU_SCENE := "res://scenes/main_menu.tscn"
## Argumenty, které znamenají „spustit hru hned“ (žádné menu).
const DIRECT_START_FLAGS := ["--test", "--host", "--server", "--join", "--character", "--no-menu", "--household"]
## C8: spouštěcí konfigurace, se kterou tato scéna skutečně běží (bez kódu postavy – jen pro testy/diagnostiku).
var launched_from_menu := false

var clock
var net: Node
var sims_root: Node3D
var sims: Array = []
var smart_objects: Array = []
## Full CharacterData stays on the authority; never add this store to replication.
var _character_records: Dictionary = {}
var _character_revisions: Dictionary = {}
var selected := 0
## B5: ořez stěn kamerou – čistě klientská prezentace (kolize, LotGrid, síť ani save se nemění).
var wall_cutaway: Node3D = null
var day_night: Node3D
var camera_rig: Node3D
var hud: CanvasLayer
var settings_menu: CanvasLayer
var psyche_fx: CanvasLayer
var _audio: Node = null
## Život domácnosti mimo rozhovory (třenice, společné chvíle, události) – jen na autoritě.
var dynamics = HouseholdDynamics.new()
var gossip = GossipNetwork.new()
var _test_mode := false
const PlacesScript := preload("res://scripts/world/places.gd")
var _eight_household_enabled := false
var _test_days := 3
## Zátěžové testy (jen headless --test): jiná domácnost z JSON souboru, posun seedů, denní výpis.
static var household_override: Array = []
var _seed_offset := 0
var _daily_stats := false
## Save slots live only on the local device. Multiplayer clients and hosts do NOT
## serialize server-owned private minds in this first offline save slice.
var _save_manager
var _save_enabled := false
var _save_elapsed := 0.0
var _save_day_due := false
var _save_loading := false
var _save_notice := ""
## H4b: serverové ukládání MP světa (jen autorita v síťovém režimu, soubor jen na serveru).
const ServerWorldStore := preload("res://scripts/save/server_world_store.gd")
const SERVER_AUTOSAVE_SECONDS := 120.0
var _server_store = null
var _server_autosave_seconds := SERVER_AUTOSAVE_SECONDS
var _server_save_elapsed := 0.0
var _server_day_due := false
## Výsledek obnovy při startu serveru ({} = nic se neobnovovalo) – HUD, log a testy.
var server_restore_result := {}

const AUTOSAVE_REAL_SECONDS := 300.0
const WORLD_CLICK_DRAG_PX := 10.0
var _world_mouse_down := false
var _world_mouse_down_at := Vector2.ZERO
var _world_dragged := false
var _last_touch_ms := -100000


func _ready() -> void:
	if should_open_menu():
		get_tree().change_scene_to_file.call_deferred(MENU_SCENE)
		return
	var cfg := net_config if not net_config.is_empty() else _config_from_args()
	if net_config.is_empty() and not _resume_config.is_empty():
		cfg = _resume_config
		_resume_config = {}
	elif net_config.is_empty() and not launch_config.is_empty():
		cfg = launch_config.duplicate(true)
		launch_config = {}
		launched_from_menu = bool(cfg.get("from_menu", false))
	# Desktop/web gameplay gets the 8-adult challenge, but isolated headless
	# tests retain their original 3-person baseline unless explicitly opted in.
	_eight_household_enabled = eight_household_default(cfg, _test_mode)
	if not household_override.is_empty():
		_eight_household_enabled = false
	# K1 kariéry: zapnuté ve skutečné hře (okno) i na dedikovaném serveru; izolované headless testy si je zapínají
	# výslovně (cfg["careers"] = true), aby kalibrované soak testy domácnosti zůstaly beze změny.
	careers_enabled = bool(cfg.get("careers", String(cfg.get("mode", "")) == "server" \
		or (DisplayServer.get_name() != "headless" and not _test_mode)))
	# (g) Účty a dluhy: výchozí stejně jako kariéry (příjmy a výdaje patří k sobě); testy si je zapínají cfg["bills"].
	bills_enabled = bool(cfg.get("bills", careers_enabled))
	# Propojení kariér s ekonomikou (CareerEconomy, docs/career-economy.md): výhled financí z příjmu kariér a nákladů
	# účtů vstupuje do JEDINÉHO finančního stresu BillsHooks. Výchozí jako kariéry ve skutečné hře / na serveru;
	# izolované headless testy (i ty, které si zapnou careers/bills) ho mají vypnuté, dokud nedají cfg["career_economy"].
	career_economy_enabled = careers_enabled and bills_enabled and bool(cfg.get("career_economy",
		String(cfg.get("mode", "")) == "server" or (DisplayServer.get_name() != "headless" and not _test_mode)))
	# B5b: denní světlo a natěsnání v místnostech (RoomAtmosphere). Výchozí ve skutečné hře a na serveru; izolované
	# headless testy (kalibrované soaky domácnosti) si ho zapínají výslovně cfg["room_light"] = true.
	room_light_enabled = bool(cfg.get("room_light", String(cfg.get("mode", "")) == "server" \
		or (DisplayServer.get_name() != "headless" and not _test_mode)))
	# (a) Terapie jako proces (6. 12. 2026): výchozí ve skutečné hře a na serveru; izolované headless testy
	# (kalibrované soaky domácnosti) si ji zapínají výslovně cfg["therapy"] = true.
	therapy_enabled = bool(cfg.get("therapy", String(cfg.get("mode", "")) == "server" \
		or (DisplayServer.get_name() != "headless" and not _test_mode)))
	# (c) „Kdo co ví“ – coming out (8. 12. 2026): výchozí ve skutečné hře a na serveru; izolované headless testy
	# (kalibrované soaky domácnosti) si ho zapínají výslovně cfg["disclosure"] = true.
	disclosure_enabled = bool(cfg.get("disclosure", String(cfg.get("mode", "")) == "server" \
		or (DisplayServer.get_name() != "headless" and not _test_mode)))
	# (a) Co z cizí skleslosti vidí lidé doma (10. 12. 2026 večer): výchozí ve skutečné hře a na serveru; izolované
	# headless testy (kalibrované soaky domácnosti) si ho zapínají výslovně cfg["seen"] = true.
	seen_enabled = bool(cfg.get("seen", String(cfg.get("mode", "")) == "server" \
		or (DisplayServer.get_name() != "headless" and not _test_mode)))
	# (g) Ozvěna kapitol (13. 12. 2026 večer): výchozí ve skutečné hře a na serveru; izolované headless testy
	# (kalibrované soaky domácnosti) si ji zapínají výslovně cfg["chapter_echo"] = true.
	echo_enabled = bool(cfg.get("chapter_echo", String(cfg.get("mode", "")) == "server" \
		or (DisplayServer.get_name() != "headless" and not _test_mode)))
	# (c) Tajemství z čekárny (14. 12. 2026): výchozí ve skutečné hře a na serveru; headless testy cfg["clinic_secret"] = true.
	clinic_secret_enabled = bool(cfg.get("clinic_secret", String(cfg.get("mode", "")) == "server" \
		or (DisplayServer.get_name() != "headless" and not _test_mode)))
	# (g) Naučené mlčení po odbytí (14. 12. 2026 večer): výchozí ve skutečné hře a na serveru; kalibrované headless
	# soaky ho nemají (mění váhy svěřování), testy si ho zapínají výslovně cfg["learned_silence"] = true.
	silence_enabled = bool(cfg.get("learned_silence", String(cfg.get("mode", "")) == "server" \
		or (DisplayServer.get_name() != "headless" and not _test_mode)))
	# (g) Comeback v kariéře (15. 12. 2026 večer): výchozí ve skutečné hře a na serveru; headless testy s kariérami
	# (test_career, kalibrované) ho nemají, nové testy si ho zapínají výslovně cfg["career_comeback"] = true.
	comeback_enabled = bool(cfg.get("career_comeback", String(cfg.get("mode", "")) == "server" \
		or (DisplayServer.get_name() != "headless" and not _test_mode)))
	# Dedikovaný server spuštěný z příkazové řádky nic nevykresluje – 3D modely nenačítá.
	if net_config.is_empty() and String(cfg.get("mode", "")) == "server":
		AssetLibrary.enabled = false
	clock = cfg.get("clock", null)
	if clock == null:
		clock = get_node("/root/GameClock")
	# Opt-in (výchozí vypnuto): most fiktivní ekonomiky -> stres/nálada. cfg["economy_psyche"] = true | {přepisy BALANCE}.
	if cfg.get("economy_psyche", false):
		var eb_cfg: Dictionary = cfg["economy_psyche"] if typeof(cfg["economy_psyche"]) == TYPE_DICTIONARY else {}
		if EconomyBridge.validate_config(eb_cfg).is_empty():
			dynamics.economy_bridge = EconomyBridge.new(eb_cfg)
		else:
			push_warning("economy_psyche: neplatná konfigurace, most zůstává vypnutý")
	# Vlasy z karet: první sestavení účesu běží ve vlákně (hra se nezasekne při vstupu postavy s novým účesem);
	# headless --test a testy zůstávají synchronní. `async_character_assets` (výchozí = visuals) umožní
	# testům zapnout přesně herní cestu i bez ostatních vizuálů.
	var async_assets: bool = AssetLibrary.enabled and bool(cfg.get("async_character_assets",
		bool(cfg.get("visuals", true)) and not _test_mode))
	if async_assets:
		load("res://scripts/assets/hair_rig.gd").async_build = true
		# Same for the authored C5 wardrobe (H3, 7 Nov 2026): decoding a garment kind took 1.5–7 s on the
		# main thread and could stall a joining client past the ENet timeout. Start all kinds now.
		ClothingWardrobe.async_load = true
		ClothingWardrobe.prewarm_async()

	if bool(cfg.get("visuals", true)):
		day_night = Node3D.new()
		day_night.set_script(DayNight)
		add_child(day_night)

	_setup_wall_cutaway()
	var builder = WorldBuilder.new(self)
	builder.include_eight_suite = _eight_household_enabled
	builder.build()
	smart_objects = builder.objects
	for cw in builder.cutaway_walls:
		wall_cutaway.register_wall(cw["node"], cw["a"], cw["b"], float(cw["h"]), cw.get("extra", []))
	_lot_init(builder)
	if day_night != null:
		for l in builder.lamps:
			day_night.add_interior_light(l)

	sims_root = Node3D.new()
	sims_root.name = "Sims"
	add_child(sims_root)

	net = Node.new()
	net.set_script(NetSession)
	net.name = "Net"
	add_child(net)
	net.setup(self, clock)
	net.welcomed.connect(_on_welcomed)
	clock.time_advanced.connect(_on_time_advanced)

	if bool(cfg.get("audio", true)):
		_audio = get_node_or_null("/root/AudioManager")
		if _audio != null:
			_audio.attach(self)

	var mode: String = cfg.get("mode", "offline")
	# Native ENet editor is available to the authenticated owner only. Server and
	# clients must agree on enabling staged RPCs; explicit test configs stay OFF
	# unless they opt in. Browser exports remain offline (no ENet transport).
	var edit_network: bool = mode != "offline" and ClassDB.class_exists("ENetMultiplayerPeer") \
		and bool(cfg.get("network_character_editor", net_config.is_empty()))
	net.character_edit_apply_rpc_enabled = edit_network
	net.character_edit_read_ui_enabled = edit_network and mode == "client"
	# H4a: ve hře postava odpojeného hráče čeká RECONNECT_GRACE_DEFAULT s na jeho návrat.
	# Injektované testovací konfigurace mají výchozí 0 (staré chování), pokud si lhůtu nezapnou.
	net.reconnect_grace_seconds = maxf(0.0, float(cfg.get("reconnect_grace",
		NetSession.RECONNECT_GRACE_DEFAULT if net_config.is_empty() else 0.0)))
	var port: int = int(cfg.get("port", Protocol.DEFAULT_PORT))
	var pname: String = String(cfg.get("name", ""))
	var code: String = String(cfg.get("character", ""))
	# Vlastní postava: lokálně se kód jen opraví (je hráčův), server ho u klienta ověří striktně.
	var my_char := {}
	if code != "" and mode != "client":
		# Nastavení obsahu platí i pro vlastní postavu: při vypnutých tématech se predispozice/traumata zahodí.
		var gs_mh := get_node_or_null("/root/GameSettings")
		var r := CharacterCodec.decode_code(code, {"mode": "repair",
			"mental_health": gs_mh.mental_health_mode() if gs_mh != null else "full"})
		if bool(r["ok"]):
			my_char = r["data"]
		else:
			push_error("Kód postavy nejde načíst: %s" % ", ".join(r["errors"]))
	match mode:
		"host", "server":
			# H4b: skutečná hra ukládá serverový svět (výchozí zapnuto); injektované testy jen opt-in.
			var persist: bool = bool(cfg.get("server_persistence", net_config.is_empty()))
			var stored := {}
			if persist:
				_server_store = ServerWorldStore.new(String(cfg.get("server_save_directory",
					"user://server_world_extreme8" if _eight_household_enabled else "user://server_world")))
				_server_autosave_seconds = maxf(5.0, float(cfg.get("server_autosave_seconds", SERVER_AUTOSAVE_SECONDS)))
				stored = _server_store.load_data()
				if not bool(stored.get("ok", false)) and String(stored.get("reason", "missing")) != "missing":
					push_warning("Uložený svět serveru nejde načíst (%s) – začíná čerstvá domácnost." % String(stored.get("reason", "")))
			var err: int = net.host(port, pname, mode == "server", my_char, not persist)
			if err != OK:
				push_error("Server se nepodařilo spustit na portu %d (chyba %d) – hraju offline." % [port, err])
				net.start_offline(pname)
				_server_store = null
				_spawn_household()
			else:
				var host_sim := _restore_server_world(stored)
				if persist and mode == "host":
					net.register_local_host(pname, my_char, host_sim)
				if _server_store != null:
					clock.day_changed.connect(_mark_server_autosave_day)
			net.assign_host_sim()
		"client":
			clock.running = true
			if async_assets:
				_prewarm_character_visual()
			var err2: int = net.join(String(cfg.get("address", "127.0.0.1")), port, pname, code,
				String(cfg.get("reconnect_token", "")))
			if err2 != OK:
				push_error("Připojení selhalo (chyba %d) – hraju offline." % err2)
				net.start_offline(pname)
				_spawn_household()
		_:
			net.start_offline(pname)
			_spawn_household()
			if not my_char.is_empty():
				var own = spawn_character(my_char, ARRIVAL_POS, 4242,
					"Ja_" + SimAgent.node_name_for(String(my_char["identity"]["first_name"])))
				if own != null:
					selected = sims.find(own)

	# Restore after default spawn, before HUD and camera observe the household.
	# In injected tests autoload/autosave are explicitly opt-in; never load test
	# fixtures or overwrite the player's real user://saves.
	# Independent save namespace avoids overwriting older three-person homes.
	_save_manager = SaveGame.new(String(cfg.get("save_directory",
		SAVE_DIR_EIGHT if _eight_household_enabled else SAVE_DIR_CLASSIC)))
	_save_enabled = not net.is_networked() and bool(cfg.get("autosave", net_config.is_empty() and not _test_mode and DisplayServer.get_name() != "headless"))
	if not net.is_networked() and bool(cfg.get("autoload", net_config.is_empty() and not _test_mode and DisplayServer.get_name() != "headless")):
		var pending: Dictionary = _save_manager.load_slot("autosave")
		if bool(pending.get("ok", false)):
			_save_loading = true
			var restored: Dictionary = SaveGame.apply(self, pending["data"])
			_save_loading = false
			if restored.get("ok", false):
				_save_notice = "Hra obnovena z " + ("záložní kopie." if pending["source"] == "backup" else "automatického uložení.")
			else:
				push_warning("Uloženou domácnost se nepodařilo obnovit: " + String(restored.get("reason", "unknown")))
		elif String(pending.get("reason", "missing")) != "missing":
			push_warning("Automatické uložení nelze načíst: " + String(pending.get("reason", "unknown")))
	if _save_enabled:
		clock.day_changed.connect(_mark_autosave_day)

	if bool(cfg.get("camera", true)):
		camera_rig = Node3D.new()
		camera_rig.set_script(CameraRig)
		add_child(camera_rig)

	if bool(cfg.get("hud", true)):
		hud = CanvasLayer.new()
		hud.set_script(Hud)
		hud.main = self
		add_child(hud)
		psyche_fx = CanvasLayer.new()
		psyche_fx.set_script(PsycheFX)
		psyche_fx.main = self
		add_child(psyche_fx)
		settings_menu = CanvasLayer.new()
		settings_menu.set_script(SettingsMenu)
		add_child(settings_menu)
		# (d) Panel ukazuje pravidla serveru a moji ochranu – explicitní vazba (Gemini #7), ne jen hledání u rodiče.
		if net != null and settings_menu.has_method("bind_net"):
			settings_menu.bind_net(net)
		if _save_notice != "":
			hud.show_notice(_save_notice)
		# Obsahové varování při prvním spuštění (ne v headless režimu a testech).
		if not _test_mode and DisplayServer.get_name() != "headless":
			settings_menu.show_first_run_warning()

	if _test_mode:
		_run_headless_test.call_deferred(_test_days)
	elif net_config.is_empty():
		print("Life Simulator spuštěn (%s) – %d postavy, %d interaktivních objektů." % [
			net.mode_name(), sims.size(), smart_objects.size()])


## C8: má se místo hry otevřít hlavní menu? Jen skutečné okno bez net_config, bez čekající konfigurace
## (menu / Znovu připojit) a bez argumentů přímého startu; headless běhy a testy menu nikdy neotevřou.
func should_open_menu() -> bool:
	if not menu_enabled or not net_config.is_empty() or not _resume_config.is_empty() or not launch_config.is_empty():
		return false
	if DisplayServer.get_name() == "headless" or not ResourceLoader.exists(MENU_SCENE):
		return false
	if not is_inside_tree() or get_tree().current_scene != self:
		return false
	var args := OS.get_cmdline_user_args()
	for flag in DIRECT_START_FLAGS:
		if args.has(flag):
			return false
	return true


## C8: návrat do hlavního menu ze hry (Nastavení → Hlavní menu). Offline se nejdřív uloží domácnost,
## hostitel uloží serverový svět, klient serveru řekne, že odchází (postava na něj nečeká).
func return_to_menu() -> bool:
	if not net_config.is_empty() or not is_inside_tree() or get_tree().current_scene != self:
		return false
	if not ResourceLoader.exists(MENU_SCENE):
		return false
	if _save_enabled:
		var r := save_game("autosave")
		if not bool(r.get("ok", false)):
			push_warning("Uložení před odchodem do menu selhalo: " + String(r.get("reason", "")))
	if _server_store != null:
		server_save_now()
		_server_store = null
	if net != null and is_instance_valid(net):
		if net.mode == net.Mode.CLIENT:
			net.request_leave()
		net.shutdown()
	get_tree().change_scene_to_file.call_deferred(MENU_SCENE)
	return true


## H4a: klientská konfigurace pro návrat ke stejné postavě ({} = návrat není možný).
func resume_config() -> Dictionary:
	if net == null or not net.can_resume():
		return {}
	var j: Dictionary = net.last_join
	return {"mode": "client", "address": String(j.get("address", "127.0.0.1")), "port": int(j.get("port", Protocol.DEFAULT_PORT)),
		"name": String(j.get("name", "")), "character": String(j.get("character", "")),
		"reconnect_token": net.my_reconnect_token}


## H4a: „Znovu připojit“ z HUD – znovu načte scénu a připojí se s jednorázovým tokenem.
## Jen pro skutečnou hru (bez net_config); testy si nový klientský svět staví samy.
func reconnect() -> bool:
	var cfg := resume_config()
	if cfg.is_empty() or not net_config.is_empty() or get_tree().current_scene != self:
		return false
	_resume_config = cfg
	net.shutdown()
	get_tree().reload_current_scene.call_deferred()
	return true


## Client only, BEFORE connecting: build one throw-away character visual so the character GLB,
## skeleton, hand/foot detail meshes and shaders are cached. Without it the first replicated
## character froze the client for 1–6 s right after the ENet handshake (measured in the H3
## three-process test), long enough for the server to drop the peer. Hair and C5 garments are not
## built here – they are asynchronous. Returns the main-thread time spent (ms).
var prewarm_visual_ms := -1.0
func _prewarm_character_visual() -> float:
	var t0 := Time.get_ticks_usec()
	var warm := Node3D.new()
	warm.set_script(SimVisualScript)
	warm.name = "PrewarmVisual"
	add_child(warm)  # _ready → _build, synchronous
	remove_child(warm)
	warm.queue_free()
	prewarm_visual_ms = (Time.get_ticks_usec() - t0) / 1000.0
	return prewarm_visual_ms


## Kam se ukládá offline domácnost: pravidlo žije v scripts/save/save_paths.gd (sdílí ho menu i svět).
const SAVE_DIR_CLASSIC := SavePaths.SAVE_DIR_CLASSIC
const SAVE_DIR_EIGHT := SavePaths.SAVE_DIR_EIGHT


static func eight_household_default(cfg: Dictionary, test_mode: bool) -> bool:
	return SavePaths.eight_household_default(cfg, test_mode)


static func offline_save_directory(cfg: Dictionary, test_mode: bool) -> String:
	return SavePaths.offline_save_directory(cfg, test_mode)


func _config_from_args() -> Dictionary:
	var args := OS.get_cmdline_user_args()
	var cfg := {"mode": "offline"}
	_test_mode = args.has("--test")
	var i := args.find("--test")
	if i >= 0 and i + 1 < args.size() and args[i + 1].is_valid_int():
		_test_days = int(args[i + 1])
	for flag in ["--host", "--server"]:
		var j := args.find(flag)
		if j >= 0:
			cfg["mode"] = flag.substr(2)
			if j + 1 < args.size() and args[j + 1].is_valid_int():
				cfg["port"] = int(args[j + 1])
	var k := args.find("--join")
	if k >= 0 and k + 1 < args.size():
		cfg["mode"] = "client"
		var addr: String = args[k + 1]
		var colon := addr.rfind(":")
		if colon > 0 and addr.substr(colon + 1).is_valid_int():
			cfg["port"] = int(addr.substr(colon + 1))
			addr = addr.substr(0, colon)
		cfg["address"] = addr
	var n := args.find("--name")
	if n >= 0 and n + 1 < args.size():
		cfg["name"] = args[n + 1]
	if args.has("--economy-psyche"):
		cfg["economy_psyche"] = true
	var ch := args.find("--character")
	if ch >= 0 and ch + 1 < args.size():
		cfg["character"] = args[ch + 1]
	if _test_mode:
		cfg["mode"] = "offline"
		var hh := args.find("--household")
		if hh >= 0 and hh + 1 < args.size():
			var parsed = JSON.parse_string(FileAccess.get_file_as_string(args[hh + 1]))
			if typeof(parsed) == TYPE_ARRAY:
				household_override = parsed
			else:
				push_error("--household: soubor %s není JSON pole postav" % args[hh + 1])
		var sd := args.find("--seed")
		if sd >= 0 and sd + 1 < args.size() and args[sd + 1].is_valid_int():
			_seed_offset = int(args[sd + 1])
		_daily_stats = args.has("--daily")
	return cfg


## Kanonická (validovaná) data členů startovní domácnosti.
static func household_characters() -> Array:
	var out: Array = []
	for entry in (household_override if not household_override.is_empty() else HOUSEHOLD):
		var d := Schema.defaults()
		for g in entry:
			if typeof(entry[g]) == TYPE_DICTIONARY and d.has(g):
				if g == "clothing":
					for cat in entry[g]:
						d[g][cat] = (entry[g][cat] as Dictionary).duplicate()
				else:
					d[g].merge(entry[g], true)
			else:
				d[g] = entry[g]
		d["v"] = Schema.VERSION
		var r := Validator.validate(d)
		if not bool(r["ok"]):
			push_error("Neplatná postava domácnosti: %s" % str(r["errors"]))
		out.append(r["data"])
	return out


func _spawn_household() -> void:
	var chars := household_characters()
	if _eight_household_enabled:
		var raw = JSON.parse_string(FileAccess.get_file_as_string(EIGHT_HOUSEHOLD_FILE))
		if raw is Array and raw.size() == 8:
			# Preserve the validation/public-private schema path of normal spawns.
			household_override = raw
			chars = household_characters()
			household_override = []
		else:
			push_error("Eight-person household fixture missing/invalid; kept old baseline")
	for idx in chars.size():
		var pos: Vector3 = HOUSEHOLD_POS[idx % HOUSEHOLD_POS.size()]
		if idx >= HOUSEHOLD_POS.size():
			pos += Vector3(0.6 * float(idx / HOUSEHOLD_POS.size()), 0, 0.5)
		var member = spawn_character(chars[idx], pos, 1000 + idx * 77 + _seed_offset * 7919)
		if _eight_household_enabled and member != null:
			# Fictional stress-test profiles differ in baseline load, vulnerability
			# and ability to draw on support. No irreversible/scripted crisis action.
			var stress_levels := [74.0, 92.0, 82.0, 77.0, 88.0, 36.0, 24.0, 85.0]
			var dep_levels := [0.56, 0.78, 0.86, 0.34, 0.43, 0.06, 0.02, 0.28]
			member.mental.stress = stress_levels[idx]
			member.mental.dep.burden = dep_levels[idx]
			member.mental.support = 0.76 if idx in [5, 6] else 0.10


## Commit a new offline character from a private creator draft. The authority
## chooses the UID and node name, validates the entire draft, and only then
## spawns the sim. Cancel/invalid requests cannot mutate the live household.
## No remotely callable entry point; multiplayer remains blocked.
func create_offline_character(candidate: Dictionary) -> Dictionary:
	if net == null or net.mode != net.Mode.OFFLINE or not net.is_authority():
		return {"ok": false, "reason": "offline_only"}
	if sims.size() >= SaveGame.MAX_SIMS:
		return {"ok": false, "reason": "household_full"}
	if typeof(candidate.get("v")) != TYPE_INT or int(candidate["v"]) != Schema.VERSION:
		return {"ok": false, "reason": "invalid_version"}
	var proposed: Dictionary = candidate.duplicate(true)
	proposed["uid"] = CharacterData.new_uid()
	for item in _character_records.values():
		if item.uid == proposed["uid"]:
			return {"ok": false, "reason": "uid_collision"}
	var gs := get_node_or_null("/root/GameSettings")
	var mh: String = gs.mental_health_mode() if gs != null else "full"
	var validated: Dictionary = Validator.validate(proposed, {"mode": "strict", "mental_health": mh})
	if not validated.get("ok", false):
		return {"ok": false, "reason": "invalid", "errors": validated.get("errors", [])}
	var new_uid: String = String(validated["data"]["uid"])
	var ident: Dictionary = validated["data"]["identity"]
	var display: String = ("%s %s" % [ident["first_name"], ident["last_name"]]).strip_edges()
	for member in sims:
		if is_instance_valid(member) and String(member.sim_name) == display:
			return {"ok": false, "reason": "duplicate_name"}
	var new_node := "Player_" + new_uid
	if find_sim(new_node) != null:
		return {"ok": false, "reason": "node_collision"}
	var agent = spawn_character(validated["data"], ARRIVAL_POS, int(Time.get_ticks_usec() % 2147483647) + 1, new_node)
	if agent == null:
		return {"ok": false, "reason": "spawn_failed"}
	selected = sims.find(agent)
	return {"ok": true, "node": String(agent.name), "uid": new_uid,
		"warnings": validated.get("warnings", [])}


## Server/offline: vytvoří postavu z KANONICKÝCH (validovaných) dat CharacterData.
## Do spawn dat (replikují se všem) jde jen veřejný snapshot; soukromé `mind` se nastaví
## až po spawnu a jen tady na autoritě. `node_name` = jedinečné jméno uzlu.
func spawn_character(cd: Dictionary, pos: Vector3, seed: int, node_name := "") -> Node:
	var c := CharacterData.new()
	c.set_from_dict(cd)
	var nm := c.display_name()
	var d := {"name": nm, "grammar": c.grammar(), "traits": c.traits(), "look": c.public_snapshot(),
		"pos": pos, "seed": seed, "node_name": node_name if node_name != "" else SimAgent.node_name_for(nm)}
	var node = net.spawn_sim(d)
	if node != null and node.has_method("apply_character_private"):
		node.apply_character_private(cd)
		_character_records[String(node.name)] = c
		_character_revisions[String(node.name)] = 0
	return node


## Volá spawn_function MultiplayerSpawneru na všech peerech: autorita dostane simulovanou
## postavu, klient jen loutku. `d` může přijít ze sítě – typy se ověřují.
func spawn_sim_node(d: Dictionary) -> Node3D:
	var nm := String(d.get("name", "Postava")) if typeof(d.get("name")) == TYPE_STRING else "Postava"
	var node_name := String(d.get("node_name", "")) if typeof(d.get("node_name")) == TYPE_STRING else ""
	if node_name == "" or node_name.length() > 64:
		node_name = SimAgent.node_name_for(nm)
	# Rysy ze sítě: jen známé id, nejvýš MAX_TRAITS (klient je zobrazuje v HUD).
	var traits: Array = []
	if typeof(d.get("traits")) == TYPE_ARRAY:
		for t in d["traits"]:
			if typeof(t) == TYPE_STRING and Traits.DEFS.has(t) and not traits.has(t) and traits.size() < Schema.MAX_TRAITS:
				traits.append(t)
	var look = d.get("look", {})
	var col := Color.GRAY
	if multiplayer.is_server():
		var s := Node3D.new()
		s.set_script(SimAgent)
		s.setup(nm, String(d.get("grammar", "m")) if typeof(d.get("grammar")) == TYPE_STRING else "m", traits,
			col, int(d.get("seed", 1)) if typeof(d.get("seed")) == TYPE_INT else 1, self)
		s.name = node_name
		s.look = look if typeof(look) == TYPE_DICTIONARY else {}
		s.position = d.get("pos", Vector3.ZERO) if typeof(d.get("pos")) == TYPE_VECTOR3 else Vector3.ZERO
		return s
	var p := Node3D.new()
	p.set_script(SimPuppet)
	var safe := {
		"name": nm,
		"grammar": d.get("grammar", "m"),
		"color": col,
		"traits": traits,
		"look": look if typeof(look) == TYPE_DICTIONARY else {},
		"pos": d.get("pos", Vector3.ZERO) if typeof(d.get("pos")) == TYPE_VECTOR3 else Vector3.ZERO,
		"node_name": node_name.validate_node_name(),
	}
	p.setup_from_data(safe, self)
	return p


func register_sim(s: Node) -> void:
	if sims.has(s) or not (s is Node3D):
		return
	sims.append(s)
	if s.has_signal("memory_added"):
		s.memory_added.connect(_on_memory)
	if s.has_method("command"):
		dynamics.register(s)
	if _audio != null:
		_audio.register_sim(s)
	if String(s.name) == net.my_sim:
		selected = sims.size() - 1


func unregister_sim(s: Node) -> void:
	_character_records.erase(String(s.name))
	_character_revisions.erase(String(s.name))
	sims.erase(s)
	selected = clampi(selected, 0, maxi(sims.size() - 1, 0))


func find_sim(node_name: String) -> Node3D:
	if node_name == "":
		return null
	var n := sims_root.get_node_or_null(NodePath(node_name))
	if n != null and sims.has(n):
		return n
	return null


## Automatic real-time interval + game-day rollover (the next frame after all
## listeners finish). Neither clock pause nor closing the HUD can disable saves.
func _mark_autosave_day(_day: int) -> void:
	_save_day_due = true


func _process(delta: float) -> void:
	if _server_store != null:
		_server_autosave_tick(delta)
		return
	if not _save_enabled or _save_loading or _save_manager == null or net == null or net.is_networked():
		return
	_save_elapsed += maxf(delta, 0.0)
	if _save_elapsed >= AUTOSAVE_REAL_SECONDS or _save_day_due:
		_save_elapsed = 0.0
		_save_day_due = false
		var result: Dictionary = save_game("autosave")
		if not bool(result.get("ok", false)):
			push_warning("Automatické ukládání selhalo: " + String(result.get("reason", "")))


## User-visible manual save, and verified auto-save. No RPC entry point.
func save_game(slot: String = "manual") -> Dictionary:
	if _save_manager == null or net == null or not is_instance_valid(net) or net.is_networked() or _save_loading:
		return {"ok": false, "reason": "offline_only"}
	var captured: Dictionary = SaveGame.capture(self)
	if not captured.get("ok", false):
		return captured
	return _save_manager.save_slot(slot, captured["data"])


## Restore only in local/offline authority; reads backup if primary is invalid.
func load_game(slot: String = "autosave") -> Dictionary:
	if _save_manager == null or net == null or not is_instance_valid(net) or net.is_networked() or _save_loading:
		return {"ok": false, "reason": "offline_only"}
	var read: Dictionary = _save_manager.load_slot(slot)
	if not read.get("ok", false):
		return read
	var preflight: Dictionary = SaveGame.validate_data(read["data"], self)
	if not preflight.get("ok", false):
		return preflight
	_save_loading = true
	var result: Dictionary = SaveGame.apply(self, read["data"])
	_save_loading = false
	if result.get("ok", false):
		_save_elapsed = 0.0
		_save_day_due = false
		result["source"] = read["source"]
		# A stale offline editor draft must never outlive a restored household.
		if hud != null and is_instance_valid(hud):
			if hud._character_editor != null and is_instance_valid(hud._character_editor):
				hud._character_editor._on_cancel()
				hud._character_editor = null
			hud._cmd_for = ""
			hud._cmd_refresh = 0.0
	return result


# ---------------------------------------------------------------- H4b: serverový svět

## Start serveru: obnoví uložený svět (když je platný), jinak spawne čerstvou domácnost.
## Vrací uzel hostitelovy uložené vlastní postavy ("" = žádná).
func _restore_server_world(stored: Dictionary) -> String:
	if not bool(stored.get("ok", false)):
		_spawn_household()
		return ""
	server_restore_result = ServerWorldStore.restore(self, stored["data"])
	if not bool(server_restore_result.get("ok", false)):
		push_warning("Uložený svět serveru nejde obnovit (%s) – začíná čerstvá domácnost." % String(server_restore_result.get("reason", "")))
		# Validace proběhla před spawnem; po selhání spawnu uprostřed obnovy svět vyčistit.
		for s in sims.duplicate():
			if is_instance_valid(s):
				if s.has_method("leave_world"):
					s.leave_world()
				unregister_sim(s)
				s.free()
		dynamics = HouseholdDynamics.new()
		gossip = GossipNetwork.new()
		_spawn_household()
		return ""
	server_restore_result["source"] = String(stored.get("source", "primary"))
	_save_notice = "Svět serveru obnoven%s: den %d, %d postav, %d čeká na návrat hráčů." % [
		" ze zálohy" if server_restore_result["source"] == "backup" else "",
		int(server_restore_result.get("day", 0)), int(server_restore_result["restored"]), int(server_restore_result["held"])]
	if net_config.is_empty():
		print(_save_notice)
	# Rychlost času dál řídí hlasy hráčů (dedikovaný server bez hráčů stojí).
	net._update_speed()
	return String(server_restore_result.get("host_sim", ""))


func _mark_server_autosave_day(_day: int) -> void:
	_server_day_due = true


func _server_autosave_tick(delta: float) -> void:
	if net == null or not is_instance_valid(net) or not net.is_networked() or not net.is_authority():
		return
	_server_save_elapsed += maxf(delta, 0.0)
	if _server_save_elapsed >= _server_autosave_seconds or _server_day_due:
		_server_save_elapsed = 0.0
		_server_day_due = false
		var r := server_save_now()
		if not bool(r.get("ok", false)):
			push_warning("Ukládání serverového světa selhalo: " + String(r.get("reason", "")))


## Server: okamžité uložení světa (autosave, zavření okna, testy). Není to RPC.
func server_save_now() -> Dictionary:
	if _server_store == null or net == null or not is_instance_valid(net) or not net.is_networked() or not net.is_authority():
		return {"ok": false, "reason": "server_only"}
	# Po shutdown() už relace hráčů neexistují – neukládat ochuzený stav přes dobrý snímek.
	if not net._connected:
		return {"ok": false, "reason": "server_closed"}
	var cap: Dictionary = ServerWorldStore.capture(self)
	if not bool(cap.get("ok", false)):
		return cap
	return _server_store.save(cap["data"])


## Background garment builds are joined before the world goes away (no unfinished
## WorkerThreadPool tasks at engine teardown). Their queued results are simply not used.
func _exit_tree() -> void:
	# GameClock je autoload a tiká dál i po odchodu světa (návrat do menu): svět ani jeho postavy už jeho
	# signály dostávat nesmí – mimo strom je `multiplayer` null a globální polohy neplatné (QA ChatGPT #665).
	_detach_from_clock()
	if _server_store != null:
		server_save_now()
	if ClothingWardrobe.async_load:
		ClothingWardrobe.wait_for_builds()
	# Totéž pro účesy (QA 11/2026): nevyzvednuté úlohy stavby vlasů zablokovaly ukončení procesu.
	HairRigScript.wait_for_builds()


func _detach_from_clock() -> void:
	if clock == null or not is_instance_valid(clock):
		return
	var pairs := [[clock.time_advanced, _on_time_advanced], [clock.day_changed, _mark_autosave_day],
		[clock.day_changed, _mark_server_autosave_day]]
	for sim in sims:
		if is_instance_valid(sim) and sim.has_method("sim_tick") and sim.get("_clock") == clock:
			pairs.append([clock.time_advanced, sim.sim_tick])
			pairs.append([clock.day_changed, sim._on_day_changed])
	for pair in pairs:
		var sig: Signal = pair[0]
		if sig.is_connected(pair[1]):
			sig.disconnect(pair[1])


## A window-close request is earlier than child teardown. Frequent interval/day
## autosaves remain the primary protection against crashes or forced process exit.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and _save_enabled:
		save_game("autosave")
	if what == NOTIFICATION_WM_CLOSE_REQUEST and _server_store != null:
		server_save_now()
	# Zavření okna je úmyslný odchod: server postavu nemá držet pro návrat (H4a).
	if what == NOTIFICATION_WM_CLOSE_REQUEST and net != null and is_instance_valid(net) and net.mode == net.Mode.CLIENT:
		net.request_leave()


## Dynamika domácnosti běží jen tam, kde je autorita (offline / server); klient vidí výsledky.
func _on_time_advanced(dm: float) -> void:
	# GameClock je autoload a tiká dál i ve chvíli, kdy svět opouští strom (návrat do menu): mimo strom
	# je `multiplayer` null a simulace už nemá co počítat (QA ChatGPT #665).
	if dynamics == null or not is_inside_tree():
		return
	# Klient, který se ještě připojuje (nebo už odpojil), nemá aktivní peer – is_server() by hlásil chybu.
	var peer := multiplayer.multiplayer_peer
	if peer != null and peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	if peer == null or multiplayer.is_server():
		# Herní účty už finanční stres počítají: izolovaný most fiktivní ekonomiky (--economy-psyche) se pak ztlumí,
		# aby se nesčítaly dva podobné stresory (běží dál jen jako pískoviště; jeho stav a save se nemění).
		dynamics.economy_psyche_muted = bills_enabled and dynamics.economy_bridge != null
		dynamics.advance(dm, sims, clock)
		if careers_enabled:
			CareerHooks.tick(self)
		if bills_enabled and lot != null:
			BillsHooks.tick(self)
		if gambling_active():
			GamblingHooks.tick(self)
		if hustle_active():
			HustleHooks.tick(self)
		if pub_active():
			PubHooks.tick(self)
		if clinic_secret_active():
			ClinicSecretHooks.tick(self)
		if therapy_active():
			TherapyHooks.tick(self)
		if disclosure_active():
			DisclosureHooks.tick(self)
		if seen_active():
			SeenStruggleHooks.tick(self)
		if _privacy_on():
			PrivacyHooks.tick(self)
		_lot_appeal_tick(dm)
		if gossip != null:
			gossip.tick(dm)
		var plates := get_node_or_null("DirtyDishes") as Node3D
		if plates != null:
			plates.visible = dynamics.has_dirty_dishes(float(clock.total_minutes))


# ---------------------------------------------------------------- parcela: režim nákupu (B1, 20. 11. 2026)
# LotGrid = data (co je koupené, kde, rozpočet). Změny jen na autoritě (offline / server); klient dostane
# veřejný snímek přes NetSession a jen přestaví uzly. Pořadí smart_objects: výchozí nábytek domu, pak koupené
# předměty s akcemi vzestupně podle uid – na serveru i klientech stejné, takže index objektu v příkazu sedí.

signal lot_changed
var lot = null
var lot_base_count := 0
var _lot_nodes := {}
var _lot_root: Node3D = null
## B2: uzly postavených stěn (wid -> StaticBody3D) a sdílené materiály.
var _wall_nodes := {}
var _wall_mats: Array = []
var _lot_appeal_minutes := 0.0
## B5b: místnosti, denní světlo a atmosféra se stíněním zdí (scripts/world/room_atmosphere.gd).
const RoomAtmosphere := preload("res://scripts/world/room_atmosphere.gd")
## B5c: umělé světlo – osvětlenost místností z koupených lamp, spínání, spotřeba, večerní nálada.
const RoomLighting := preload("res://scripts/world/room_lighting.gd")
## B5d: podlahy a povrchy stěn (katalog, vlhkost, plíseň) a jejich vizuál.
const SurfaceFinish := preload("res://scripts/world/surface_finish.gd")
const FinishVisual := preload("res://scripts/world/finish_visual.gd")
var _finish_visual: Node3D = null
## Jak často (herní minuty) se přepočítá, které lampy svítí, a naúčtuje jejich spotřeba.
const LAMP_TICK := 5.0
var _lamp_minutes := 0.0
## Poslední vyhodnocení lamp (lit regiony, napájení) – pro testy a UI.
var lamp_state: Dictionary = {}
var room_light_enabled := true
## Série hodin v šeru za dne podle jména uzlu postavy (neukládá se – po načtení hry začíná znovu od nuly).
var _room_state: Dictionary = {}
var buy_mode: CanvasLayer = null
## Atmosféra: od kolika bodů (LotGrid.appeal_at) vzniká nálada; kontrola jednou za herní hodinu.
const LOT_APPEAL_GOOD := 5.0
const LOT_APPEAL_BAD := -4.0
## B4: pant křídla dveří (vizuál).
const LotDoor := preload("res://scripts/world/lot_door.gd")
var _open_mats: Array = []
## B4b-2: Blender modely otvorů (assets/models/*.glb, zdroj tools/blender/openings_b4b.py). Bez modelu (dedikovaný
## server, chybí soubor, opening_models = false) se staví procedurální náhrada jako dřív.
const DOOR_LEAF_W := 0.87
const DOOR_LEAF_H := 1.978
const WINDOW_MODELS := {"window": "window_1000", "window_wide": "window_1500"}
const WINDOW_MODEL_SIZE := {"window": Vector2(1.0, 1.2), "window_wide": Vector2(1.5, 1.6)}
var opening_models := true


## Instance modelu otvoru, nebo null. Sklo dostane sdílený skleněný materiál a nevrhá stín.
func _opening_model(model_name: String) -> Node3D:
	if not opening_models or model_name == "" or not AssetLibrary.has_model(model_name):
		return null
	var n := AssetLibrary.instantiate(model_name)
	if n == null:
		return null
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if String(m.name).ends_with("_glass"):
			m.material_override = _open_mats[2]
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	n.set_meta("lot_model", model_name)
	return n


func _lot_init(builder) -> void:
	lot = LotGrid.new()
	builder.describe_lot(lot)
	lot_base_count = smart_objects.size()
	_lot_root = Node3D.new()
	_lot_root.name = "LotItems"
	add_child(_lot_root)
	# B5d: povrchy (podlahy, obklady stěn) – vizuál z LotGrid.finishes; textury jen ve vizuálním běhu.
	_finish_visual = Node3D.new()
	_finish_visual.set_script(FinishVisual)
	_finish_visual.name = "Finishes"
	_finish_visual.lot = lot
	_finish_visual.annex = _eight_household_enabled
	_finish_visual.cutaway = wall_cutaway
	_finish_visual.textures = day_night != null
	_lot_root.add_child(_finish_visual)


## Autorita: nákup / prodej / přesun / stěny. kind "buy" args [id, cx, cz, rot]; "sell" [uid];
## "move" [uid, cx, cz, rot]; "wall" [x0, z0, x1, z1] (mřížkové body hran); "unwall" [wid];
## B4: "open" [wid, druh, posun v buňkách] (dveře/okno do stěny); "unopen" [oid] (vybourat a zazdít).
## B4b: "lock" [oid, zámek] – "" odemknout, "*" pro všechny, jméno uzlu postavy = projde jen ona. Kdo smí
## zamykat za koho, hlídá NetSession (klient jen za sebe); tady se ověří existence postavy a pravidla parcely.
## Vrací {"ok", "reason", ...}; reason je kód LotGrid.REASON_TEXT.
func lot_apply_action(kind: String, args: Array, actor: String = "") -> Dictionary:
	if lot == null or (net != null and net.is_networked() and not net.is_authority()):
		return {"ok": false, "reason": "not_authority"}
	var now := float(clock.total_minutes)
	var r: Dictionary
	match kind:
		"buy":
			if args.size() != 4:
				return {"ok": false, "reason": "unknown_item"}
			r = lot.buy(args[0], args[1], args[2], args[3], now, actor)
		"sell":
			if args.size() != 1:
				return {"ok": false, "reason": "unknown_uid"}
			if typeof(args[0]) == TYPE_INT and lot_item_in_use(int(args[0])):
				return {"ok": false, "reason": "in_use"}
			r = lot.sell(args[0], now, actor)
		"move":
			if args.size() != 4:
				return {"ok": false, "reason": "unknown_uid"}
			if typeof(args[0]) == TYPE_INT and lot_item_in_use(int(args[0])):
				return {"ok": false, "reason": "in_use"}
			r = lot.move(args[0], args[1], args[2], args[3], now, actor)
		"wall":
			if args.size() != 4:
				return {"ok": false, "reason": "wall_bad"}
			# B3: zeď nesmí zazdít postavu, ke které se dosud dalo dojít (uvízla by, nebo by „procházela zdí“).
			var sim_pts: Array = []
			for s in sims:
				if is_instance_valid(s) and not bool(s.get("away")):
					sim_pts.append(Vector2(s.global_position.x, s.global_position.z))
			if lot.wall_traps(args[0], args[1], args[2], args[3], sim_pts):
				return {"ok": false, "reason": "traps_sim"}
			# B4b: … ani postavu, které jinou cestu zavírá zamčené dveře (zeď by ji uvěznila za cizím zámkem).
			if lot.traps_in_lock_views(func(p: Array) -> bool: return lot.wall_traps(args[0], args[1], args[2], args[3], p), lot_sim_points()):
				return {"ok": false, "reason": "traps_sim"}
			r = lot.build_wall(args[0], args[1], args[2], args[3], now, actor)
		"unwall":
			if args.size() != 1:
				return {"ok": false, "reason": "unknown_wid"}
			r = lot.remove_wall(args[0], now, actor)
		"open":
			if args.size() != 3:
				return {"ok": false, "reason": "opening_bad"}
			r = lot.build_opening(args[0], args[1], args[2], now, actor)
		"unopen":
			if args.size() != 1:
				return {"ok": false, "reason": "unknown_oid"}
			# Zazdění dveří nesmí nikoho zavřít (stejně jako stavba zdi – B3 traps_sim).
			var door_pts: Array = []
			for s in sims:
				if is_instance_valid(s) and not bool(s.get("away")):
					door_pts.append(Vector2(s.global_position.x, s.global_position.z))
			if lot.opening_traps(args[0], door_pts):
				return {"ok": false, "reason": "door_traps"}
			if lot.traps_in_lock_views(func(p: Array) -> bool: return lot.opening_traps(args[0], p), lot_sim_points()):
				return {"ok": false, "reason": "door_traps"}
			r = lot.remove_opening(args[0], now, actor)
		"lock":
			if args.size() != 2:
				return {"ok": false, "reason": "lock_bad"}
			if typeof(args[1]) == TYPE_STRING and String(args[1]) != "" and String(args[1]) != LotGrid.LOCK_ALL \
					and LotGrid.valid_lock(args[1]) and find_sim(String(args[1])) == null:
				return {"ok": false, "reason": "lock_who"}
			# B4b-3: vyražené dveře zámek neudrží, dokud je někdo neopraví (odemknout jde vždy).
			if typeof(args[1]) == TYPE_STRING and String(args[1]) != "" and typeof(args[0]) == TYPE_INT \
					and privacy_is_broken(int(args[0])):
				return {"ok": false, "reason": "door_broken"}
			r = lot.set_lock(args[0], args[1], lot_sim_points())
		"finish":
			# B5d: [druh, id, cx, cz] – povrch pro region kotvy. Cenu a nahrazované povrchy určí autorita.
			if args.size() != 4:
				return {"ok": false, "reason": "finish_bad"}
			var q := finish_quote(args[0], args[1], args[2], args[3])
			if not bool(q["ok"]):
				return {"ok": false, "reason": String(q["reason"])}
			r = lot.add_finish(args[0], args[1], args[2], args[3], int(q["price"]), q["fids"], now, actor)
		"unfinish":
			if args.size() != 1:
				return {"ok": false, "reason": "unknown_fid"}
			r = lot.remove_finish(args[0], now, actor)
		_:
			return {"ok": false, "reason": "unknown_item"}
	if bool(r.get("ok", false)):
		lot_sync_nodes()
		lot_changed.emit()
	return r


## B4b: [[jméno uzlu postavy, poloha (x, z)], …] všech postav – kontrola, že zámek nikoho nezavře.
func lot_sim_points() -> Array:
	var out: Array = []
	for s in sims:
		# K1: postava v práci není na parcele (nikoho nezavírá a zámek ji nemůže uvěznit).
		if is_instance_valid(s) and not bool(s.get("away")):
			out.append([String(s.name), Vector2(s.global_position.x, s.global_position.z)])
	return out


## B4b: klíč „mé“ postavy pro zámek: v síti postava hráče, offline právě vybraná postava. "" = žádná.
func lot_my_sim() -> String:
	if net != null and net.mode != net.Mode.OFFLINE:
		return String(net.my_sim)
	if sims.is_empty():
		return ""
	var s = sims[clampi(selected, 0, sims.size() - 1)]
	return String(s.name) if is_instance_valid(s) else ""


## B4b: popis zámku pro UI („odemčeno“, „zamčeno pro všechny“, „zamčeno – jen Ana“).
func lot_lock_text(lock: String) -> String:
	if lock == "":
		return "odemčeno"
	if lock == LotGrid.LOCK_ALL:
		return "zamčeno pro všechny"
	var s := find_sim(lock)
	var who := lock
	if s != null and s.get("sim_name") != null:
		who = String(s.get("sim_name")).split(" ")[0]
	return "zamčeno – jen %s" % who


## Někdo předmět používá, jde k němu nebo ho má ve frontě příkazů → nesmí zmizet ani se přesunout.
func lot_item_in_use(uid: int) -> bool:
	var n = _lot_nodes.get(uid, null)
	if n == null or not is_instance_valid(n):
		return false
	if n.has_method("reserve"):
		for u in n.users:
			if u != null and is_instance_valid(u):
				return true
	for s in sims:
		if not is_instance_valid(s) or s.get("player_queue") == null:
			continue
		for cmd in s.player_queue:
			if cmd.get("target") == n:
				return true
	return false


func lot_node(uid: int) -> Node3D:
	return _lot_nodes.get(uid, null)


## Uvede uzly do souladu s LotGrid (nákup, prodej, přesun, načtení hry, snímek ze serveru).
func lot_sync_nodes() -> void:
	if lot == null:
		return
	for uid in _lot_nodes.keys():
		var rec = lot.items.get(uid, null)
		var n: Node3D = _lot_nodes[uid]
		if rec == null or not is_instance_valid(n) or String(n.get_meta("lot_item", "")) != String(rec["id"]):
			_lot_remove_node(uid)
	for uid in lot.sorted_uids():
		if _lot_nodes.has(uid):
			LotFurnisher.place(lot, _lot_nodes[uid], uid)
			continue
		var node := LotFurnisher.build_item(lot, uid)
		_lot_root.add_child(node)
		_lot_nodes[uid] = node
		if node.has_meta("lot_light") and day_night != null:
			day_night.add_interior_light(node.get_meta("lot_light"))
		if node.has_meta("lot_light") and not _lamp_view.is_empty():
			node.get_meta("lot_light").set_meta("lamp_on", (_lamp_view["on"] as Dictionary).has(int(uid)))
	smart_objects.resize(lot_base_count)
	for uid in lot.sorted_uids():
		var n2: Node3D = _lot_nodes[uid]
		if n2.has_method("reserve"):
			smart_objects.append(n2)
	_lot_sync_walls()
	if _finish_visual != null and is_instance_valid(_finish_visual):
		_finish_visual.sync()


## B5d: nabídka povrchu pro region kotvy (cx, cz) – autorita i náhled v UI (klient z veřejného snímku; rozhoduje
## server). Vrací {ok, reason, price, refund, fids (nahrazované), key, kind, m2, label}. Typy se kontrolují.
func finish_quote(surface: Variant, id: Variant, cx: Variant, cz: Variant) -> Dictionary:
	var bad := {"ok": false, "reason": "finish_bad", "price": 0, "refund": 0, "fids": [], "key": "", "kind": "", "m2": 0.0, "label": ""}
	if lot == null or typeof(surface) != TYPE_STRING or not SurfaceFinish.SURFACES.has(String(surface)) or not SurfaceFinish.has(surface, id):
		return bad
	var why: String = lot.check_finish_anchor(cx, cz)
	if why != "":
		bad["reason"] = why
		return bad
	var t: Dictionary = RoomAtmosphere.finish_targets(lot, _eight_household_enabled, String(surface), int(cx), int(cz))
	var kind := String(t["kind"])
	var out := bad.duplicate()
	out["key"] = String(t["key"])
	out["kind"] = kind
	out["label"] = String((t["region"] as Dictionary).get("label", ""))
	if kind == "outside" or kind == "away":
		out["reason"] = "finish_outside"
		return out
	var m2: float = RoomAtmosphere.surface_m2(lot, t["region"], String(surface))
	out["m2"] = m2
	if m2 <= 0.0:
		out["reason"] = "finish_outside"
		return out
	var fids: Array = t["fids"]
	if not fids.is_empty() and String(lot.finishes[int(fids[fids.size() - 1])]["id"]) == String(id):
		out["reason"] = "finish_same"
		return out
	var now := float(clock.total_minutes) if clock != null else 0.0
	var refund := 0
	for f in fids:
		refund += int(lot.finish_refund_value(int(f), now))
	out["price"] = SurfaceFinish.price(String(id), m2)
	out["refund"] = refund
	out["fids"] = fids
	if int(out["price"]) > int(lot.funds) + refund:
		out["reason"] = "funds"
		return out
	if lot.finishes.size() - fids.size() >= LotGrid.MAX_FINISHES:
		out["reason"] = "finish_limit"
		return out
	out["ok"] = true
	out["reason"] = ""
	return out


## B5d: jedna herní hodina vlhkosti povrchů (jen autorita). Mokrý region = koupelna nebo místnost se sprchou;
## okno (denní světlo) = větrání. Při změně pásma (sucho / vlhko / plíseň) se přestaví vizuál a rozešle snímek.
func finish_damp_hour(hours: float = 1.0) -> bool:
	if lot == null or lot.finishes.is_empty() or (net != null and net.is_networked() and not net.is_authority()):
		return false
	var wet: Dictionary = RoomAtmosphere.wet_keys(lot, _eight_household_enabled)
	var changed := false
	for fid in lot.sorted_fids():
		var f: Dictionary = lot.finishes[fid]
		var c: Vector2 = lot.cell_center(int(f["cx"]), int(f["cz"]))
		var reg: Dictionary = RoomAtmosphere.region_base(Vector3(c.x, 0.0, c.y), _eight_household_enabled, lot, false)
		var kind := String(reg["kind"])
		if kind == "outside" or kind == "away":
			continue
		var d := SurfaceFinish.damp_step(float(f["damp"]), String(f["id"]), wet.has(String(reg["key"])),
			float(reg.get("df", 0.0)) > 0.0, hours)
		if lot.set_finish_damp(int(fid), d):
			changed = true
	if changed:
		lot_sync_nodes()
		lot_changed.emit()
		if net != null and is_instance_valid(net) and net.has_method("broadcast_lot") and net.is_networked() and net.is_authority():
			net.broadcast_lot()
	return changed


## Stěny (B2): uzel na každou stěnu z LotGrid; změněná nebo zbořená stěna se postaví znovu / odstraní.
func _lot_sync_walls() -> void:
	for wid in _wall_nodes.keys():
		var rec = lot.walls.get(wid, null)
		var n: Node3D = _wall_nodes[wid]
		if rec == null or not is_instance_valid(n) or String(n.get_meta("wall_key", "")) != _wall_key(rec):
			_wall_nodes.erase(wid)
			if is_instance_valid(n):
				n.get_parent().remove_child(n)
				n.queue_free()
	for wid in lot.sorted_wids():
		if _wall_nodes.has(wid):
			continue
		var node := _build_wall_node(lot.walls[wid])
		_lot_root.add_child(node)
		_wall_nodes[wid] = node
		if wall_cutaway != null:
			var ab: Array = lot.wall_world(lot.walls[wid])
			wall_cutaway.register_wall(node, ab[0], ab[1], LotGrid.WALL_HEIGHT)


## Klíč uzlu stěny: souřadnice + otvory (osazení/vybourání dveří uzel postaví znovu).
func _wall_key(w: Dictionary) -> String:
	var k := "%d,%d,%d,%d" % [int(w["x0"]), int(w["z0"]), int(w["x1"]), int(w["z1"])]
	if lot != null and w.has("wid"):
		for o in lot.openings_of(int(w["wid"])):
			k += "|%d:%s@%d" % [int(o["oid"]), String(o["kind"]), int(o["at"])]
	return k


func wall_node(wid: int) -> Node3D:
	return _wall_nodes.get(wid, null)


## Omítnutá stěna s tmavším soklem. Tloušťka a výška z LotGrid; kolize = jeden kvádr (vrstva 1 jako dům).
## Mírné prodloužení o půl tloušťky zakryje spáry v rozích a T-spojích.
func _build_wall_node(w: Dictionary) -> StaticBody3D:
	if _wall_mats.is_empty():
		var plaster := StandardMaterial3D.new()
		plaster.albedo_color = Color(0.83, 0.8, 0.74)
		plaster.roughness = 0.92
		var skirt := StandardMaterial3D.new()
		skirt.albedo_color = Color(0.32, 0.28, 0.24)
		skirt.roughness = 0.55
		if day_night != null:
			# Vizuální běh: jemná nerovnost omítky (šum v drsnosti a normále), headless testy bez textur.
			var noise := FastNoiseLite.new()
			noise.frequency = 0.08
			noise.seed = 7
			var rough_tex := NoiseTexture2D.new()
			rough_tex.noise = noise
			rough_tex.seamless = true
			plaster.roughness_texture = rough_tex
			var nrm := NoiseTexture2D.new()
			nrm.noise = noise
			nrm.seamless = true
			nrm.as_normal_map = true
			nrm.bump_strength = 1.5
			plaster.normal_enabled = true
			plaster.normal_texture = nrm
			plaster.normal_scale = 0.25
			plaster.uv1_triplanar = true
			plaster.uv1_scale = Vector3(0.6, 0.6, 0.6)
		_wall_mats = [plaster, skirt]
	var ab: Array = lot.wall_world(w)
	var a: Vector2 = ab[0]
	var b: Vector2 = ab[1]
	var length := a.distance_to(b) + LotGrid.WALL_THICK
	var h := LotGrid.WALL_HEIGHT
	var t := LotGrid.WALL_THICK
	var body := StaticBody3D.new()
	body.name = "Wall_%d" % int(w["wid"])
	body.collision_layer = 1
	body.collision_mask = 0
	body.set_meta("lot_wall", int(w["wid"]))
	body.set_meta("wall_key", _wall_key(w))
	var mid := (a + b) * 0.5
	body.position = Vector3(mid.x, 0.0, mid.y)
	# Lokální osa X = délka stěny.
	body.rotation_degrees = Vector3(0, 0.0 if is_equal_approx(a.y, b.y) else 90.0, 0)
	var ops: Array = lot.openings_of(int(w["wid"])) if w.has("wid") else []
	if not ops.is_empty():
		_build_wall_with_openings(body, a.distance_to(b), ops, not is_equal_approx(a.y, b.y))
		return body
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(length, h, t)
	shape.shape = box
	shape.position = Vector3(0, h * 0.5, 0)
	body.add_child(shape)
	var mesh := BoxMesh.new()
	mesh.size = Vector3(length, h, t)
	var mi := MeshInstance3D.new()
	mi.name = "Body"
	mi.mesh = mesh
	mi.material_override = _wall_mats[0]
	mi.position = Vector3(0, h * 0.5, 0)
	body.add_child(mi)
	var sk_mesh := BoxMesh.new()
	sk_mesh.size = Vector3(length - 0.004, 0.09, t + 0.024)
	var sk := MeshInstance3D.new()
	sk.name = "Skirting"
	sk.mesh = sk_mesh
	sk.material_override = _wall_mats[1]
	sk.position = Vector3(0, 0.045, 0)
	sk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(sk)
	return body


## B4: stěna s otvory – plné kusy (omítka + sokl), nadpraží, parapety, zárubně/rámy, sklo, křídla dveří.
## Lokální osa X = délka stěny; s = vzdálenost od začátku stěny (x0, z0). Svislá stěna je otočená o 90°, takže
## lokální +X tam míří k menšímu z → s se převádí se znaménkem (sgn). Kolize: plné kusy, nadpraží, parapety
## a celé okno; rozsah dveří kolizi nemá. TODO(Blender): nahradit procedurální zárubně a křídla assety.
func _build_wall_with_openings(body: StaticBody3D, wall_len: float, ops: Array, vertical: bool) -> void:
	if _open_mats.is_empty():
		var frame := StandardMaterial3D.new()
		frame.albedo_color = Color(0.9, 0.88, 0.83)
		frame.roughness = 0.45
		var leaf := StandardMaterial3D.new()
		leaf.albedo_color = Color(0.36, 0.25, 0.17)
		leaf.roughness = 0.6
		var glass := StandardMaterial3D.new()
		glass.albedo_color = Color(0.72, 0.82, 0.86, 0.22)
		glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		glass.roughness = 0.04
		glass.metallic_specular = 0.9
		glass.cull_mode = BaseMaterial3D.CULL_DISABLED
		var metal := StandardMaterial3D.new()
		metal.albedo_color = Color(0.7, 0.68, 0.62)
		metal.metallic = 0.9
		metal.roughness = 0.3
		_open_mats = [frame, leaf, glass, metal]
	var h := LotGrid.WALL_HEIGHT
	var t := LotGrid.WALL_THICK
	var sgn := -1.0 if vertical else 1.0
	var half := wall_len * 0.5
	var fr := 0.06
	var spans: Array = []
	for o in ops:
		var s0 := float(o["at"]) * LotGrid.CELL
		spans.append([s0, s0 + float(LotGrid.opening_cells(String(o["kind"]))) * LotGrid.CELL, o])
	spans.sort_custom(func(p, q): return float(p[0]) < float(q[0]))
	# Plné kusy mezi otvory; krajní prodloužené o půl tloušťky (spáry v rozích jako u plné stěny).
	var s := -t * 0.5
	var idx := 0
	for sp in spans:
		_ow_piece(body, "Body_%d" % idx, s, float(sp[0]), 0.0, h, sgn, half, true)
		s = float(sp[1])
		idx += 1
	_ow_piece(body, "Body_%d" % idx, s, wall_len + t * 0.5, 0.0, h, sgn, half, true)
	for sp in spans:
		var o: Dictionary = sp[2]
		var k := String(o["kind"])
		var info: Dictionary = LotGrid.OPENINGS[k]
		var oid := int(o["oid"])
		var s0: float = sp[0]
		var s1: float = sp[1]
		var head := float(info["head"])
		var sill := float(info["sill"])
		_ow_piece(body, "Header_%d" % oid, s0, s1, head, h, sgn, half, false)
		if sill > 0.0:
			_ow_piece(body, "Sill_%d" % oid, s0, s1, 0.0, sill, sgn, half, true)
		var mid := ((s0 + s1) * 0.5 - half) * sgn
		var width := s1 - s0
		var holder := Node3D.new()
		holder.name = ("Door_%d" if LotGrid.is_door(k) else "Window_%d") % oid
		holder.position = Vector3(mid, 0, 0)
		holder.set_meta("lot_opening", oid)
		body.add_child(holder)
		var win_glb: Node3D = null if LotGrid.is_door(k) else _opening_model(String(WINDOW_MODELS.get(k, "")))
		if win_glb == null:
			_ow_box(holder, "JambA", Vector3(fr, head - sill, t + 0.03), Vector3(-width * 0.5 + fr * 0.5, (sill + head) * 0.5, 0), _open_mats[0])
			_ow_box(holder, "JambB", Vector3(fr, head - sill, t + 0.03), Vector3(width * 0.5 - fr * 0.5, (sill + head) * 0.5, 0), _open_mats[0])
			_ow_box(holder, "FrameTop", Vector3(width, fr, t + 0.03), Vector3(0, head - fr * 0.5, 0), _open_mats[0])
		if LotGrid.is_door(k):
			# Křídlo na pantu u sloupku A; otevírá ho LotDoor, když jde kolem postava (jen vizuál, bez kolize).
			var hinge := Node3D.new()
			hinge.name = "Hinge"
			hinge.set_script(LotDoor)
			hinge.position = Vector3(-width * 0.5 + fr, 0, t * 0.5 - 0.02)
			var lw := width - fr * 2.0 - 0.01
			# B4b: oid kvůli zámku (kontrolka, otevírání jen postavě s klíčem), šířka kvůli poloze kontrolky.
			hinge.set("oid", oid)
			hinge.set("leaf_w", lw)
			hinge.set("world", self)
			holder.add_child(hinge)
			var leaf_glb := _opening_model("door_leaf")
			if leaf_glb != null:
				# B4b-2: Blender křídlo (rám, dvě kazety, klika s rozetou, vložka, tři panty); pant v x = 0, křídlo k +x,
				# líc z = 0, rub z = −0,04 – stejně jako procedurální deska.
				leaf_glb.name = "Leaf"
				leaf_glb.scale = Vector3(lw / DOOR_LEAF_W, (head - fr - 0.012) / DOOR_LEAF_H, 1.0)
				hinge.add_child(leaf_glb)
			else:
				_ow_box(hinge, "Leaf", Vector3(lw, head - fr - 0.012, 0.04), Vector3(lw * 0.5, (head - fr) * 0.5, -0.02), _open_mats[1])
				_ow_box(hinge, "Handle", Vector3(0.12, 0.025, 0.05), Vector3(lw - 0.1, 1.02, 0.025), _open_mats[3])
				_ow_box(hinge, "HandleBack", Vector3(0.12, 0.025, 0.05), Vector3(lw - 0.1, 1.02, -0.065), _open_mats[3])
		elif win_glb != null:
			# B4b-2: Blender okno (rám, středový sloupek, dvě křídla, sklo, kličky, vnitřní parapet, venkovní plech).
			win_glb.name = "WindowModel"
			var msz: Vector2 = WINDOW_MODEL_SIZE[k]
			win_glb.position = Vector3(0, sill, 0)
			win_glb.scale = Vector3(width / msz.x, (head - sill) / msz.y, 1.0)
			holder.add_child(win_glb)
			var wcs := CollisionShape3D.new()
			wcs.name = "WindowCollision_%d" % oid
			var wbs := BoxShape3D.new()
			wbs.size = Vector3(width, head - sill, t)
			wcs.shape = wbs
			wcs.position = Vector3(mid, (sill + head) * 0.5, 0)
			body.add_child(wcs)
		else:
			_ow_box(holder, "FrameBottom", Vector3(width, fr, t + 0.03), Vector3(0, sill + fr * 0.5, 0), _open_mats[0])
			_ow_box(holder, "Mullion", Vector3(0.04, head - sill - fr * 2.0, 0.05), Vector3(0, (sill + head) * 0.5, 0), _open_mats[0])
			var gl := _ow_box(holder, "Glass", Vector3(width - fr * 2.0, head - sill - fr * 2.0, 0.012), Vector3(0, (sill + head) * 0.5, 0), _open_mats[2])
			gl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_ow_box(holder, "SillBoard", Vector3(width + 0.08, 0.03, t + 0.1), Vector3(0, sill - 0.015, 0), _open_mats[0])
			# Okno je pro postavy neprůchozí → kolize přes celý otvor.
			var cs := CollisionShape3D.new()
			cs.name = "WindowCollision_%d" % oid
			var bs := BoxShape3D.new()
			bs.size = Vector3(width, head - sill, t)
			cs.shape = bs
			cs.position = Vector3(mid, (sill + head) * 0.5, 0)
			body.add_child(cs)


## Kus omítnuté stěny od s0 do s1 (podél stěny) a od výšky y0 do y1, s kolizí; od podlahy i sokl.
func _ow_piece(body: StaticBody3D, pname: String, s0: float, s1: float, y0: float, y1: float, sgn: float, half: float, skirt: bool) -> void:
	var length := s1 - s0
	if length <= 0.001 or y1 - y0 <= 0.001:
		return
	var t := LotGrid.WALL_THICK
	var cx := ((s0 + s1) * 0.5 - half) * sgn
	var mi := _ow_box(body, pname, Vector3(length, y1 - y0, t), Vector3(cx, (y0 + y1) * 0.5, 0), _wall_mats[0])
	mi.set_meta("wall_piece", true)
	var shape := CollisionShape3D.new()
	shape.name = pname + "_Col"
	var box := BoxShape3D.new()
	box.size = Vector3(length, y1 - y0, t)
	shape.shape = box
	shape.position = Vector3(cx, (y0 + y1) * 0.5, 0)
	body.add_child(shape)
	if skirt and y0 <= 0.0:
		var sk := _ow_box(body, pname + "_Skirting", Vector3(maxf(length - 0.004, 0.001), 0.09, t + 0.024), Vector3(cx, 0.045, 0), _wall_mats[1])
		sk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _ow_box(parent: Node3D, bname: String, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.name = bname
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)
	return mi


func _lot_remove_node(uid: int) -> void:
	var n: Node3D = _lot_nodes.get(uid, null)
	_lot_nodes.erase(uid)
	if n == null or not is_instance_valid(n):
		return
	for s in sims:
		if not is_instance_valid(s) or s.get("player_queue") == null:
			continue
		s.player_queue = s.player_queue.filter(func(cmd): return cmd.get("target") != n)
	if n.has_meta("lot_light") and day_night != null:
		day_night.interior_lights.erase(n.get_meta("lot_light"))
	smart_objects.erase(n)
	n.get_parent().remove_child(n)
	n.queue_free()


## Klient: převezme veřejný snímek parcely od serveru.
func lot_apply_public(snapshot: Variant) -> bool:
	if lot == null or not lot.apply_public(snapshot):
		return false
	lot_sync_nodes()
	lot_changed.emit()
	return true


## Uložení: sekce "lot" (GameSave). Obnova: položky, které už nejdou umístit, se vrátí za zaplacenou cenu.
func lot_restore(data: Variant) -> Dictionary:
	if lot == null:
		return {"ok": false, "reason": "bad_lot"}
	var r: Dictionary
	if typeof(data) == TYPE_DICTIONARY and not (data as Dictionary).is_empty():
		r = lot.from_dict(data, float(clock.total_minutes))
	else:
		lot.reset()
		r = {"ok": true, "kept": [], "dropped": 0, "refund": 0}
	if bool(r.get("ok", false)):
		lot_sync_nodes()
		lot_changed.emit()
	return r


## Tagy koupených předmětů s akcemi, které by vznikly obnovou snímku (validace uložené hry před obnovou).
func lot_expected_tags(data: Variant) -> Dictionary:
	var tags: Array = []
	var caps: Array = []
	for i in lot_base_count:
		tags.append(String(smart_objects[i].object_tag))
		caps.append(int(smart_objects[i].capacity))
	if lot == null or typeof(data) != TYPE_DICTIONARY or (data as Dictionary).is_empty():
		return {"ok": true, "tags": tags, "caps": caps}
	var plan: Dictionary = lot.plan_restore(data)
	if not bool(plan["ok"]):
		return {"ok": false, "reason": String(plan["reason"])}
	for rec in plan["kept"]:
		var tag := String(LotGrid.Catalog.get_item(String(rec["id"]))["tag"])
		if tag != "":
			tags.append(tag)
			caps.append(int(LotGrid.Catalog.get_item(String(rec["id"]))["cap"]))
	return {"ok": true, "tags": tags, "caps": caps}


## Atmosféra prostoru → krátkodobá nálada (jen autorita, jednou za herní hodinu).
## B5b: atmosféra se počítá jen ze zdrojů ve stejné místnosti (zdi stíní, RoomAtmosphere.appeal_in); jen když je
## na parcele něco koupeného nebo postaveného (výchozí dům bez nákupů = beze změny). Denní světlo a natěsnání
## (room_light_enabled) běží vždy; spánek, noc a pobyt mimo parcelu se nepočítají.
func _lot_appeal_tick(dm: float) -> void:
	if lot == null:
		_lot_appeal_minutes = 0.0
		return
	var appeal_on: bool = not (lot.items.is_empty() and lot.openings.is_empty() and lot.finishes.is_empty())
	if not appeal_on and not room_light_enabled:
		_lot_appeal_minutes = 0.0
		return
	_lot_appeal_minutes += maxf(dm, 0.0) if is_finite(dm) else 0.0
	if room_light_enabled:
		_lamp_tick(dm)
	if _lot_appeal_minutes < 60.0:
		return
	_lot_appeal_minutes = fmod(_lot_appeal_minutes, 60.0)
	finish_damp_hour(1.0)
	room_atmosphere_hour(appeal_on)


## Jedna herní hodina atmosféry pro všechny postavy (veřejné kvůli testům). appeal_on = počítat atmosféru věcí.
func room_atmosphere_hour(appeal_on: bool = true) -> void:
	if lot == null:
		return
	var sources: Array = RoomAtmosphere.appeal_sources(lot, _eight_household_enabled) if appeal_on else []
	var hour_f: float = fmod(float(clock.total_minutes), 1440.0) / 60.0 if clock != null else 12.0
	var sun_v: float = RoomAtmosphere.sun(hour_f)
	var regions := {}
	var counts := {}
	for s in sims:
		if not is_instance_valid(s) or s.get("mood") == null:
			continue
		var away: bool = bool(s.get("away")) if s.get("away") != null else false
		var reg: Dictionary = RoomAtmosphere.region_at(s.global_position, _eight_household_enabled, lot, away)
		regions[s] = reg
		if not away:
			counts[reg["key"]] = int(counts.get(reg["key"], 0)) + 1
	var lighting: Dictionary = room_lighting_state(hour_f) if room_light_enabled else {"lamps": [], "lit": {}, "powered": true}
	var alive := {}
	for s in regions:
		var reg: Dictionary = regions[s]
		alive[String(s.name)] = true
		if appeal_on:
			var a: float = RoomAtmosphere.appeal_in(sources, Vector2(s.global_position.x, s.global_position.z), String(reg["key"]))
			if a >= LOT_APPEAL_GOOD:
				s.mood.add_moodlet("hezky_domov", "Hezky zařízený domov", "stastny", minf(2.0 + (a - LOT_APPEAL_GOOD) * 0.6, 6.0), 90.0)
			elif a <= LOT_APPEAL_BAD:
				s.mood.add_moodlet("ponury_kout", "Ponurý, zanedbaný kout", "nesvuj", -minf(2.0 + (LOT_APPEAL_BAD - a) * 0.6, 6.0), 90.0)
			# B5d: plíseň / vlhko / čerstvě předělaný pokoj (jen bdící postava v regionu s povrchem).
			var fin: Dictionary = reg.get("fin", {})
			if not fin.is_empty():
				var finfo := {"mould": bool(fin.get("mould", false)), "band": int(fin.get("band", 0)),
					"fresh": (float(clock.total_minutes) if clock != null else 0.0) - float(fin.get("built_at", -1.0e12)) < SurfaceFinish.FRESH_MINUTES}
				var awake_f: bool = not (s.has_method("_is_sleeping") and s._is_sleeping())
				var fm2: Dictionary = SurfaceFinish.hour_moodlet(finfo, awake_f)
				if not fm2.is_empty():
					s.mood.add_moodlet(String(fm2["id"]), String(fm2["label"]), String(fm2["emo"]), float(fm2["strength"]), float(fm2["duration"]))
		if not room_light_enabled:
			continue
		var awake: bool = not (s.has_method("_is_sleeping") and s._is_sleeping())
		var burden := 0.0
		var dep = s.mental.get("dep") if s.get("mental") != null else null
		if dep != null:
			burden = float(dep.burden)
		var st: Dictionary = _room_state.get(String(s.name), {})
		var eff: Dictionary = RoomAtmosphere.hour_effect(st, RoomAtmosphere.light(reg, hour_f), sun_v, awake, burden)
		# B5c: večerní světlo (umělé) – vlastní série „eve_h“ vedle denní „dark_h“.
		var illum: Dictionary = RoomLighting.illuminance(reg, lighting["lamps"], (lighting["lit"] as Dictionary).has(String(reg["key"])), bool(lighting["powered"]))
		var eve: Dictionary = RoomLighting.evening_effect(st, reg, illum, sun_v, awake, bool(lighting["powered"]))
		var st2: Dictionary = (eff["state"] as Dictionary).duplicate()
		st2["eve_h"] = int(eve["state"]["eve_h"])
		_room_state[String(s.name)] = st2
		var m: Dictionary = eff["moodlet"]
		if not m.is_empty():
			s.mood.add_moodlet(String(m["id"]), String(m["label"]), String(m["emo"]), float(m["strength"]), float(m["duration"]))
		var m2: Dictionary = eve["moodlet"]
		if not m2.is_empty():
			s.mood.add_moodlet(String(m2["id"]), String(m2["label"]), String(m2["emo"]), float(m2["strength"]), float(m2["duration"]))
		var db: float = float(eff["burden"])
		if db != 0.0 and dep != null:
			var cap := 1.0
			if s.has_method("mental_cfg") and dep.has_method("_cap"):
				cap = float(dep._cap(s.mental_cfg()))
			# Úleva nikdy nezvedne zátěž na strop; zhoršení se zastaví na stropu (vypnutá témata = nízký strop).
			if db < 0.0:
				dep.burden = maxf(float(dep.burden) + db, 0.0)
			elif float(dep.burden) < cap:
				dep.burden = minf(float(dep.burden) + db, cap)
		if awake:
			var c: Dictionary = RoomAtmosphere.crowd_effect(reg, int(counts.get(reg["key"], 0)))
			if not c.is_empty():
				s.mood.add_moodlet(String(c["id"]), String(c["label"]), String(c["emo"]), float(c["strength"]), float(c["duration"]))
	# Úklid stavu postav, které už nejsou ve hře.
	for k in _room_state.keys():
		if not alive.has(k):
			_room_state.erase(k)


## B5c: stav umělého světla teď – {lamps, lit: {key: true}, powered, sun}. Regiony svítí, když je v nich bdící
## postava na parcele a venku je šero (RoomLighting.lit_regions).
func room_lighting_state(hour_f: float = NAN) -> Dictionary:
	if not is_finite(hour_f):
		hour_f = fmod(float(clock.total_minutes), 1440.0) / 60.0 if clock != null else 12.0
	var sun_v: float = RoomAtmosphere.sun(hour_f)
	var powered: bool = not bills_power_off()
	var occupied := {}
	for s in sims:
		if not is_instance_valid(s) or s.get("mood") == null:
			continue
		if s.get("away") != null and bool(s.get("away")):
			continue
		if s.has_method("_is_sleeping") and s._is_sleeping():
			continue
		occupied[String(RoomAtmosphere.region_at(s.global_position, _eight_household_enabled, lot, false)["key"])] = true
	return {"lamps": RoomLighting.lamps(lot, _eight_household_enabled), "lit": RoomLighting.lit_regions(occupied, sun_v, powered),
		"powered": powered, "sun": sun_v}


## B5c: co se má zobrazit: {on: {uid: true}, power_off}. Autorita ho počítá v _lamp_tick, klient dostává od serveru
## (lamps_apply_remote). Prázdné = lampy jdou podle soumraku (výchozí chování, např. bez světla místností).
var _lamp_view: Dictionary = {}


func _apply_lamp_view() -> void:
	if _lamp_view.is_empty():
		return
	var on: Dictionary = _lamp_view["on"]
	for uid in _lot_nodes:
		var n = _lot_nodes[uid]
		if is_instance_valid(n) and n.has_meta("lot_light"):
			var light = n.get_meta("lot_light")
			if is_instance_valid(light):
				light.set_meta("lamp_on", on.has(int(uid)))
	if day_night != null and is_instance_valid(day_night) and day_night.get("power_off") != null:
		day_night.power_off = bool(_lamp_view["power_off"])
		if day_night.has_method("apply_lamps"):
			day_night.apply_lamps()


## B5c: stav lamp pro nově připojeného hráče: [uids, power_off].
func lamp_net_state() -> Array:
	if _lamp_view.is_empty():
		return [[], false]
	return [(_lamp_view["on"] as Dictionary).keys(), bool(_lamp_view["power_off"])]


## B5c: klient převezme od serveru, které lampy svítí. Striktní kontrola (typy, počet ≤ limit předmětů parcely,
## nezáporná celá čísla bez duplicit); neplatný paket nic nezmění. Neznámé uid (parcela ještě nedorazila) se
## podrží a použijí, až se uzel postaví.
func lamps_apply_remote(on_uids: Variant, power_off: Variant) -> bool:
	if typeof(power_off) != TYPE_BOOL:
		return false
	if typeof(on_uids) != TYPE_PACKED_INT32_ARRAY and typeof(on_uids) != TYPE_ARRAY:
		return false
	var cap: int = RoomLighting.MAX_LAMP_UIDS
	if on_uids.size() > cap:
		return false
	var on := {}
	for u in on_uids:
		if typeof(u) != TYPE_INT or int(u) <= 0 or on.has(int(u)):
			return false
		on[int(u)] = true
	_lamp_view = {"on": on, "power_off": bool(power_off)}
	_apply_lamp_view()
	return true


## B5c: každých LAMP_TICK herních minut rozsvítí/zhasne koupené lampy podle obsazených místností, zhasne vše při
## odpojeném proudu a naúčtuje spotřebu svítících lamp do energie domácnosti. Jen autorita (volá _lot_appeal_tick).
func _lamp_tick(dm: float) -> void:
	if lot == null or not is_finite(dm) or dm <= 0.0:
		return
	_lamp_minutes += dm
	if _lamp_minutes < LAMP_TICK:
		return
	# Odečíst zpracovaný čas (audit Gemini 7. 12.: nulování ztrácelo zbytek nad 5 min); nevyřízený přebytek po
	# velkém skoku času je omezený na hodinu, aby se spotřeba nedohaněla donekonečna.
	var minutes := minf(_lamp_minutes, 60.0)
	_lamp_minutes = minf(_lamp_minutes - minutes, 60.0)
	lamp_state = room_lighting_state()
	var lit: Dictionary = lamp_state["lit"]
	var on_uids := {}
	for l in lamp_state["lamps"]:
		if lit.has(String(l["key"])):
			on_uids[int(l["uid"])] = true
	_lamp_view = {"on": on_uids, "power_off": not bool(lamp_state["powered"])}
	_apply_lamp_view()
	if net != null and is_instance_valid(net) and net.has_method("broadcast_lamps"):
		net.broadcast_lamps(on_uids.keys(), not bool(lamp_state["powered"]))
	var used: float = RoomLighting.usage_minutes(lamp_state["lamps"], lit, minutes)
	if used > 0.0 and _bills_on():
		var b = BillsHooks.bills_of(self)
		if b != null:
			b.note_usage("light", used)


## Popis místnosti pro UI (režim nákupu): region, plocha, prosvětlení, atmosféra se stíněním zdí.
## Běží i na klientovi (z veřejného snímku parcely); výsledek je jen informativní.
func room_info(p: Vector3) -> Dictionary:
	if lot == null or not is_finite(p.x) or not is_finite(p.z):
		return {}
	var reg: Dictionary = RoomAtmosphere.region_at(p, _eight_household_enabled, lot, false)
	var hour_i: int = int(fmod(float(clock.total_minutes), 1440.0) / 60.0) if clock != null else 12
	var powered: bool = not bills_power_off()
	var key := "%d:%d:%s:%.2f:%.2f:%d:%s" % [lot.revision, lot._layout_serial, String(reg["key"]), p.x, p.z, hour_i, str(powered)]
	if key == _room_info_key:
		return _room_info_cache
	var sources: Array = RoomAtmosphere.appeal_sources(lot, _eight_household_enabled)
	var a: float = RoomAtmosphere.appeal_in(sources, Vector2(p.x, p.z), String(reg["key"]))
	var hour_f: float = fmod(float(clock.total_minutes), 1440.0) / 60.0 if clock != null else 12.0
	var out := reg.duplicate()
	out["appeal"] = a
	out["light"] = RoomAtmosphere.light(reg, hour_f)
	out["text"] = RoomAtmosphere.describe(reg, a)
	# B5c: jak tu bude večer, když tu někdo bude vzhůru (lampy v místnosti + stropní světla, proud).
	var illum: Dictionary = RoomLighting.illuminance(reg, RoomLighting.lamps(lot, _eight_household_enabled), true, powered)
	out["evening_lux"] = float(illum["lux"])
	var ew := RoomLighting.evening_word(reg, illum, powered)
	out["evening"] = ew
	if ew != "":
		out["text"] = String(out["text"]) + " · " + ew
	_room_info_key = key
	_room_info_cache = out
	return out


var _room_info_key := ""
var _room_info_cache := {}


## Režim nákupu (B): jen s HUD a kamerou. V MP smí nakupovat jen hráč s postavou (ověřuje server).
func toggle_buy_mode() -> void:
	if hud == null or camera_rig == null or lot == null:
		return
	if buy_mode != null and is_instance_valid(buy_mode):
		buy_mode.close()
		return
	if settings_menu != null and settings_menu.is_open():
		return
	buy_mode = CanvasLayer.new()
	buy_mode.set_script(BuyMode)
	buy_mode.main = self
	add_child(buy_mode)


## Požadavek z UI: offline/host se provede hned, klient pošle RPC serveru.
func request_lot_action(kind: String, args: Array) -> void:
	if net == null:
		return
	net.request_lot_action(kind, args)


## Klíč místa bodu světa (Places): pevné zóny domu, přístavba (jen když je postavená), místnost postavená
## hráčem (LotGrid.enclosing_door, cache v LotGrid). Pro paměť míst ve stopách traumatu (5. 12. 2026).
func place_key(p: Vector3) -> String:
	return PlacesScript.place_key(p, _eight_household_enabled, lot, false)


func get_smart_objects() -> Array:
	return smart_objects


# ---------------------------------------------------------------- (a) vlastní místa a zvyky (Territory)

func _territory_on() -> bool:
	return dynamics != null and dynamics.get("territory") != null and _gossip_authority()


## SimAgent začal činnost (volá _begin_acting). Vrací kód TerritoryHooks.on_action_started ("" = nic).
func territory_action_started(s: Node, action: Dictionary, obj) -> String:
	if not _territory_on():
		return ""
	return TerritoryHooks.on_action_started(self, s, action, obj)


## Váha předmětu pro AI (svůj / cizí / ničí).
func territory_weight(s: Node, obj, critical: bool) -> float:
	if not _territory_on():
		return 1.0
	return TerritoryHooks.object_weight(self, s, obj, critical)


## Násobič kvality spánku (cizí postel spí hůř).
func territory_sleep_mult(s: Node, obj) -> float:
	if not _territory_on():
		return 1.0
	return TerritoryHooks.sleep_mult(self, s, obj)


## Soukromý řádek vlastníkovi (net_detail → HUD).
func territory_line(s: Node) -> String:
	if not _territory_on():
		return ""
	return TerritoryHooks.private_line(self, s)


func get_sims() -> Array:
	return sims


# ---------------------------------------------------------------- práce (K1, 24. 11. 2026)
# Career (data) žije v HouseholdDynamics, dopady aplikuje CareerHooks. Jen autorita (offline / server).

var _work_exit: Node3D = null
## K1: zapnuté kariéry (viz _ready).
var careers_enabled := true

## Bod na konci chodníku, kudy postavy odcházejí do práce (a kam se vracejí, když se návrat nedá určit).
func work_exit() -> Node3D:
	if _work_exit == null or not is_instance_valid(_work_exit):
		_work_exit = Marker3D.new()
		_work_exit.name = "WorkExit"
		add_child(_work_exit)
		_work_exit.position = WORK_EXIT_POS
	return _work_exit


const WORK_EXIT_POS := Vector3(0.0, 0.0, 12.0)


func career_ai_choice(s: Node) -> String:
	if dynamics == null or s == null or not _gossip_authority() or not careers_enabled:
		return ""
	return CareerHooks.ai_choice(self, s)


func career_alarm(s: Node) -> bool:
	if dynamics == null or s == null or not careers_enabled or not _gossip_authority():
		return false
	return CareerHooks.alarm(self, s)


func career_begin(s: Node, action_id: String) -> Dictionary:
	if dynamics == null or s == null or not _gossip_authority():
		return {"ok": false}
	return CareerHooks.begin(self, s, action_id)


func career_finished(s: Node, act: Dictionary, frac: float, interrupted: bool, reason: String) -> void:
	if dynamics == null or s == null or not _gossip_authority():
		return
	CareerHooks.finished(self, s, act, frac, interrupted, reason)


## Kód důvodu, proč kariérní akce teď nejde ("" = jde). Jen autorita.
func career_command_block(s: Node, action_id: String) -> String:
	if dynamics == null or s == null or not _gossip_authority():
		return "unknown"
	if not careers_enabled:
		return "unknown"
	return CareerHooks.command_block(self, s, action_id)


func career_block_text(code: String) -> String:
	if code in ["has_reference", "ref_pending", "ask_cooldown", "no_voucher", "no_request", "cand_employed",
			"nothing_to_hide", "busy", "minor"]:
		return CareerComebackScript.block_text(code)
	return CareerScript.block_text(code)


## (g) Comeback v kariéře: zapnutý (viz _ready) jen spolu s kariérami a jen na autoritě.
var comeback_enabled := true


func comeback_active() -> bool:
	return careers_enabled and comeback_enabled and dynamics != null and dynamics.get("career_comeback") != null \
		and _gossip_authority()


# ---------------------------------------------------------------- účty a dluhy ((g), 25. 11. 2026)
# HouseholdBills (data) žije v HouseholdDynamics, dopady aplikuje BillsHooks. Jen autorita (offline / server).

## (g): zapnuté účty (viz _ready; výchozí = jako kariéry – bez příjmů by domácnost jen splácela).
var bills_enabled := true
## Propojení kariér s ekonomikou (viz _ready a scripts/sim/career_economy.gd); vyžaduje kariéry i účty.
var career_economy_enabled := false


func _bills_on() -> bool:
	return bills_enabled and dynamics != null and dynamics.get("bills") != null and lot != null and _gossip_authority()


## Testy / ladění: false = AI o penězích samo nerozhoduje (hráčské příkazy fungují dál).
var bills_ai := true


func bills_ai_choice(s: Node) -> String:
	if s == null or not bills_ai or not _bills_on():
		return ""
	return BillsHooks.ai_choice(self, s)


## Kód důvodu, proč peněžní akce teď nejde ("" = jde). Jen autorita.
func bills_command_block(s: Node, action_id: String) -> String:
	if s == null or not _bills_on():
		return "unknown"
	return BillsHooks.command_block(self, s, action_id)


func bills_block_text(code: String) -> String:
	return BillsScript.block_text(code)


func bills_finished(s: Node, act: Dictionary, interrupted: bool) -> void:
	if s == null or not _bills_on():
		return
	BillsHooks.finished(self, s, act, interrupted)


## "" = objekt jde použít; "power" (odpojený proud) / "pantry" (není z čeho vařit).
func bills_object_block(tag: String) -> String:
	if not _bills_on():
		return ""
	return BillsHooks.object_block(self, tag)


func bills_power_off() -> bool:
	return _bills_on() and BillsHooks.power_off(self)
	

# ---------------------------------------------------------------- hazard ((g), 26. 11. 2026)
# GamblingLedger (data) žije v HouseholdDynamics, dopady aplikuje GamblingHooks. Peníze = rozpočet parcely,
# proto je hazard zapnutý spolu s účty (bez nich zůstává sázení jen behaviorální závislostí v Substances).

## Testy / ladění: false = AI o přiznání / sebevyloučení samo nerozhoduje (sázení vybírá planner dál).
var gambling_ai := true


func gambling_active() -> bool:
	return _bills_on() and dynamics.get("gambling") != null


func gambling_ai_choice(s: Node) -> String:
	if s == null or not gambling_ai or not gambling_active():
		return ""
	return GamblingHooks.ai_choice(self, s)


## Kód důvodu, proč akce hazardu teď nejde ("" = jde). Jen autorita.
func gambling_command_block(s: Node, action_id: String) -> String:
	if s == null or not gambling_active():
		return "unknown"
	return GamblingHooks.command_block(self, s, action_id)


func gambling_block_text(code: String) -> String:
	return GamblingScript.block_text(code)


func gambling_finished(s: Node, interrupted: bool) -> bool:
	if s == null or not gambling_active():
		return false
	return GamblingHooks.finished(self, s, interrupted)


func gambling_exit_finished(s: Node, act: Dictionary, interrupted: bool) -> void:
	if s == null or not gambling_active():
		return
	GamblingHooks.finished_exit(self, s, act, interrupted)


# ---------------------------------------------------------------- šedá ekonomika (K2, 27. 11. 2026)
# Hustle (data) žije v HouseholdDynamics.hustle, dopady aplikuje HustleHooks. Peníze = rozpočet parcely, proto
# je zapnutá spolu s účty. Jen autorita (offline / server); klient posílá jen příkaz, NetSession ho ověří.

## Testy / ladění: false = AI samo nekšeftuje ani se nepřiznává (hráčské příkazy fungují dál).
var hustle_ai := true


func hustle_active() -> bool:
	return _bills_on() and dynamics.get("hustle") != null


func hustle_ai_choice(s: Node) -> String:
	if s == null or not hustle_ai or not hustle_active():
		return ""
	return HustleHooks.ai_choice(self, s)


## Kód důvodu, proč akce šedé ekonomiky teď nejde ("" = jde). Jen autorita.
func hustle_command_block(s: Node, action_id: String) -> String:
	if s == null or not hustle_active():
		return "unknown"
	return HustleHooks.command_block(self, s, action_id)


func hustle_block_text(code: String) -> String:
	return HustleScript.block_text(code)


## Odchod na kšeft (SimAgent._begin_acting u akce s „away“ + „hustle“). Vrací {"ok", "reason", "line"}.
func hustle_begin(s: Node, action_id: String) -> Dictionary:
	if s == null or not hustle_active():
		return {"ok": false, "reason": "unknown"}
	return HustleHooks.begin(self, s, action_id)


func hustle_finished(s: Node, act: Dictionary, frac: float, interrupted: bool) -> void:
	if s == null or not hustle_active():
		return
	HustleHooks.finished(self, s, act, frac, interrupted)


# ---------------------------------------------------------------- hospoda U Viaduktu ((b) svět, 16. 12. 2026)
# Pub (data) žije v HouseholdDynamics.pub, dopady aplikuje PubHooks. Pivo se platí z rozpočtu parcely, proto je
# hospoda zapnutá spolu s účty. Jen autorita (offline / server); klient posílá jen příkaz, NetSession ho ověří.

## Testy / ladění: false = AI samo do hospody nechodí (hráčské příkazy fungují dál).
var pub_ai := true


func pub_active() -> bool:
	return _bills_on() and dynamics.get("pub") != null


func pub_ai_choice(s: Node) -> String:
	if s == null or not pub_ai or not pub_active():
		return ""
	return PubHooks.ai_choice(self, s)


## "" = příkaz jde; jinak kód důvodu (Pub.block_text).
func pub_command_block(s: Node, action_id: String) -> String:
	if s == null or not pub_active():
		return "unknown"
	return PubHooks.command_block(self, s, action_id)


func pub_block_text(code: String) -> String:
	return PubHooks.block_text(code)


## Odchod do hospody (SimAgent._begin_acting u akce s „away“ + „pub“). Vrací {"ok", "reason", "line"}.
func pub_begin(s: Node, action_id: String) -> Dictionary:
	if s == null or not pub_active():
		return {"ok": false, "reason": "unknown"}
	return PubHooks.begin(self, s, action_id)


func pub_finished(s: Node, act: Dictionary, frac: float, interrupted: bool) -> void:
	if s == null or not pub_active():
		return
	PubHooks.finished(self, s, act, frac, interrupted)


# ---------------------------------------------------------------- terapie ((a), 6. 12. 2026)
# Therapy (data) žije v HouseholdDynamics.therapy, dopady aplikuje TherapyHooks. Přes pojišťovnu bez peněz, soukromě
# z rozpočtu parcely. Jen autorita (offline / server); klient posílá jen příkaz, NetSession ho ověří.

## Zapnutí (viz _ready). Testy / ladění: therapy_ai = false → AI se samo neobjednává ani nechodí (hráč ano).
var therapy_enabled := true
var therapy_ai := true


func therapy_active() -> bool:
	return therapy_enabled and dynamics != null and dynamics.get("therapy") != null and _gossip_authority()


func therapy_ai_choice(s: Node) -> String:
	if s == null or not therapy_ai or not therapy_active():
		return ""
	return TherapyHooks.ai_choice(self, s)


## Kód důvodu, proč akce terapie teď nejde ("" = jde). Jen autorita.
func therapy_command_block(s: Node, action_id: String) -> String:
	if s == null or not therapy_active():
		return "unknown"
	return TherapyHooks.command_block(self, s, action_id)


func therapy_block_text(code: String) -> String:
	return TherapyHooks.block_text(code)


## Odchod na sezení (SimAgent._begin_acting u akce s „away“ + „therapy“). Vrací {"ok", "reason", "line"}.
func therapy_begin(s: Node, action_id: String) -> Dictionary:
	if s == null or not therapy_active():
		return {"ok": false, "reason": "unknown"}
	return TherapyHooks.begin(self, s, action_id)


func therapy_finished(s: Node, act: Dictionary, frac: float, interrupted: bool) -> void:
	if s == null or not therapy_active():
		return
	TherapyHooks.finished(self, s, act, frac, interrupted)


# ---------------------------------------------------------------- soukromí za dveřmi (B4b-2, 25. 11. 2026)
# DoorPrivacy (data) žije v HouseholdDynamics.privacy, dopady dělá PrivacyHooks. Jen autorita (offline / server).

## B4b-2: AI se samo zamyká při sprše / stažení do postele / spánku (testy a ladění mohou vypnout).
var privacy_enabled := true


# ---------------------------------------------------------------- (c) „kdo co ví“: coming out (8. 12. 2026)
# Disclosure (data) žije v HouseholdDynamics.disclosure, dopady aplikuje DisclosureHooks. Jen autorita.
## Zapnutí (viz _ready). Testy / ladění: disclosure_ai = false → AI samo nic neříká (hráč ano; vyzrazení běží).
var disclosure_enabled := true
var disclosure_ai := true


func disclosure_active() -> bool:
	return disclosure_enabled and dynamics != null and dynamics.get("disclosure") != null and _gossip_authority()


## Komu to AI postava `s` teď řekne (null = nikomu). Volá SimAgent._decide.
func disclosure_ai_choice(s: Node) -> Node:
	if s == null or not disclosure_ai or not disclosure_active():
		return null
	return DisclosureHooks.ai_choice(self, s)


## Proč `s` nemůže říct `x`, kdo je ("" = může). Server ověřuje každý příkaz; HUD tím filtruje nabídku.
func disclosure_command_block(s: Node, x: Node, action_id: String) -> String:
	if s == null or x == null or not disclosure_active():
		return "unknown"
	return DisclosureHooks.command_block(self, s, x, action_id)


func disclosure_block_text(code: String) -> String:
	return DisclosureHooks.block_text(code)


## Coming out (SimAgent._start_come_out). Vrací {"outcome", "facets", "p", "reply"} nebo {"outcome": "blocked", "block"}.
func disclosure_come_out(s: Node, x: Node) -> Dictionary:
	if s == null or x == null or not disclosure_active():
		return {"outcome": "blocked", "block": "unknown"}
	return DisclosureHooks.come_out(self, s, x)


# ---------------------------------------------------------------- (g) ozvěna kapitol (13. 12. 2026 večer)
# ChapterEcho (data) žije v HouseholdDynamics.chapter_echo, dopady aplikuje ChapterEchoHooks. Jen autorita.
## Zapnutí (viz _ready). Testy / ladění: echo_ai = false → AI samo nenabízí ani se neotevírá (hráč ano; jizvy a drby běží).
var echo_enabled := true
var echo_ai := true


func echo_active() -> bool:
	return echo_enabled and dynamics != null and dynamics.get("chapter_echo") != null and _gossip_authority()


## SimAgent._on_day_changed: kapitoly, které se postavě dnes uzavřely.
func echo_chapters_closed(s: Node, closed: Array) -> void:
	if s == null or not echo_active():
		return
	ChapterEchoHooks.on_closed(self, s, closed)


func echo_ai_choice(s: Node) -> Dictionary:
	if s == null or not echo_ai or not echo_active():
		return {}
	return ChapterEchoHooks.ai_choice(self, s)


## Kód důvodu, proč akce ozvěny teď nejde ("" = jde). Jen autorita.
func echo_command_block(s: Node, x: Node, action_id: String) -> String:
	if s == null or x == null or not echo_active():
		return "unknown"
	return ChapterEchoHooks.command_block(self, s, x, action_id)


func echo_block_text(code: String) -> String:
	return ChapterEchoHooks.block_text(code)


## Rozhovor o jizvě (SimAgent._start_echo). Vrací {"outcome", "opener", "reply", …} nebo {"outcome": "blocked", "block"}.
func echo_start(s: Node, x: Node, action_id: String) -> Dictionary:
	if s == null or x == null or not echo_active():
		return {"outcome": "blocked", "block": "unknown"}
	return ChapterEchoHooks.start(self, s, x, action_id)


# ---------------------------------------------------------------- (g) naučené mlčení po odbytí (14. 12. 2026 večer)
# LearnedSilence (data) žije v HouseholdDynamics.silence, dopady LearnedSilenceHooks. Jen autorita.
var silence_enabled := true


func silence_active() -> bool:
	return silence_enabled and dynamics != null and dynamics.get("silence") != null and _gossip_authority()


## SimAgent._start_confide: `s` se svěřil(a) a `l` to odbyl(a).
func silence_on_brushed(s: Node, l: Node, theme: String) -> void:
	if silence_active():
		LearnedSilenceHooks.on_brushed(self, s, l, theme)


## Povedené svěření / rozhovor (kvalita q) – korektivní zkušenost.
func silence_on_heard(s: Node, l: Node, theme: String, q: float) -> void:
	if silence_active():
		LearnedSilenceHooks.on_heard(self, s, l, theme, q)


## SimAgent._start_apology: `brusher` se omluvil(a) postavě `s` (accepted / partial).
func silence_on_apology(s: Node, brusher: Node, outcome: String) -> void:
	if silence_active():
		LearnedSilenceHooks.on_apology(self, s, brusher, outcome)


## Váha cíle pro AI svěření (UtilityPlanner přes SimAgent.silence_target_weight). 1,0 bez dat.
func silence_target_weight(s: Node, x: Node, theme: String) -> float:
	if not silence_active():
		return 1.0
	return LearnedSilenceHooks.target_weight(self, s, x, theme)


# ---------------------------------------------------------------- (c) tajemství z čekárny polikliniky (14. 12. 2026)
# ClinicSecret (data) žije v HouseholdDynamics.clinic_secret, dopady aplikuje ClinicSecretHooks. Jen autorita.
## Zapnutí (viz _ready). Testy: clinic_secret_ai = false → AI samo nevynáší (hráč ano).
var clinic_secret_enabled := true
var clinic_secret_ai := true


func clinic_secret_active() -> bool:
	return clinic_secret_enabled and dynamics != null and dynamics.get("clinic_secret") != null \
		and dynamics.get("clinic") != null and _gossip_authority()


func clinic_secret_ai_choice(s: Node) -> Dictionary:
	if s == null or not clinic_secret_ai or not clinic_secret_active():
		return {}
	return ClinicSecretHooks.ai_choice(self, s)


## Kód důvodu, proč vynesení teď nejde ("" = jde). s = vynášeč, x = posluchač. Jen autorita.
func clinic_secret_command_block(s: Node, x: Node, action_id: String) -> String:
	if s == null or x == null or not clinic_secret_active():
		return "unknown"
	return ClinicSecretHooks.command_block(self, s, x, action_id)


func clinic_secret_block_text(code: String) -> String:
	return ClinicSecretHooks.block_text(code)


## Oběť vynesení před posluchačem `l` (null = žádná). Jen autorita – klient ji nepodstrčí.
func clinic_secret_victim(a: Node, l: Node) -> Node:
	if a == null or l == null or not clinic_secret_active():
		return null
	return ClinicSecretHooks.victim_for(self, a, l)


## Vynesení (SimAgent._start_clinic_secret). {"outcome", "opener", "reply", …} nebo {"outcome": "blocked", "block"}.
func clinic_secret_start(s: Node, x: Node, action_id: String) -> Dictionary:
	if s == null or x == null or not clinic_secret_active():
		return {"outcome": "blocked", "block": "unknown"}
	return ClinicSecretHooks.start(self, s, x, action_id)


## Proč posluchač `x` teď nemůže oběti `v` říct, kdo ji vynesl ("" = může). Jen autorita (15. 12. 2026).
func clinic_tell_command_block(x: Node, v: Node, action_id: String) -> String:
	if x == null or v == null or not clinic_secret_active():
		return "unknown"
	return ClinicSecretHooks.tell_command_block(self, x, v, action_id)


## Říct oběti, kdo ji vynesl (SimAgent._start_clinic_tell). {"outcome": "told", "tone", …} nebo {"outcome": "blocked", "block"}.
func clinic_tell_start(x: Node, v: Node, action_id: String) -> Dictionary:
	if x == null or v == null or not clinic_secret_active():
		return {"outcome": "blocked", "block": "unknown"}
	return ClinicSecretHooks.tell_start(self, x, v, action_id)


# ---------------------------------------------------------------- (a) co z cizí skleslosti vidí lidé doma (10. 12. 2026)
# SeenStruggle (data) žije v HouseholdDynamics.seen, dopady aplikuje SeenStruggleHooks. Jen autorita.
var seen_enabled := true


func seen_active() -> bool:
	return seen_enabled and dynamics != null and dynamics.get("seen") != null and _gossip_authority()


func _privacy_on() -> bool:
	return privacy_enabled and dynamics != null and dynamics.get("privacy") != null and lot != null and _gossip_authority()


## SimAgent začal činnost (volá _begin_acting). Vrací kód PrivacyHooks.on_action_started ("" = zamčeno).
func privacy_action_started(s: Node, action: Dictionary) -> String:
	if not _privacy_on():
		return "off"
	return PrivacyHooks.on_action_started(self, s, action)


## knocker narazil(a) na osobní zámek postavy locker → {"answer": …} ({} = systém vypnutý → staré chování).
func privacy_knock(knocker: Node, locker: Node) -> Dictionary:
	if not _privacy_on():
		return {}
	return PrivacyHooks.knock(self, knocker, locker)


## Zámek dveří z rozhodnutí AI: stejná cesta a pravidla jako hráčův příkaz (LotGrid.check_lock), v síti
## se klientům rozešle veřejný snímek parcely (kontrolka u kliky).
func privacy_set_lock(oid: int, lock: String) -> Dictionary:
	var r := lot_apply_action("lock", [oid, lock], "")
	if bool(r.get("ok", false)) and net != null and is_instance_valid(net) and net.has_method("broadcast_lot") \
			and net.is_networked() and net.is_authority():
		net.broadcast_lot()
	return r


## B4b-3: jsou dveře oid vyražené (nejdou zamknout)? Jen autorita; na klientovi false (rozhoduje server).
func privacy_is_broken(oid: int) -> bool:
	return _privacy_on() and dynamics.privacy.is_broken(oid)


## B4b-3: tah zalézt po hádce do pokoje (utility AI, coping „hide“). 0 = nic.
func privacy_sulk_urge(s: Node) -> float:
	if not _privacy_on():
		return 0.0
	return PrivacyHooks.sulk_urge(self, s)


## B4b-3: AI odmítnutá za zamčenými dveřmi – vyrazí je? (vzácně; následky v PrivacyHooks.force_door)
func privacy_ai_force(s: Node, locker: Node, lock_key: String) -> bool:
	if not _privacy_on():
		return false
	var ok := PrivacyHooks.ai_try_force(self, s, locker, lock_key)
	if ok:
		privacy_broadcast()
	return ok


## B4b-3: postava sim_key (hráčova) vyrazí dveře oid. {"ok", "reason", …}; důvody PrivacyHooks.FORCE_TEXT.
func privacy_force_door(sim_key: String, oid: int) -> Dictionary:
	if not _privacy_on():
		return {"ok": false, "reason": "off"}
	var s := _real_sim(sim_key)
	if s == null:
		return {"ok": false, "reason": "no_sim"}
	var r: Dictionary = PrivacyHooks.force_door(self, s, oid, false)
	if bool(r.get("ok", false)):
		privacy_broadcast()
	return r


## B4b-3: oprava vyražených dveří z rozpočtu domácnosti (platí postava sim_key; "" = bez jména).
func privacy_repair_door(sim_key: String, oid: int) -> Dictionary:
	if not _privacy_on():
		return {"ok": false, "reason": "off"}
	return PrivacyHooks.repair(self, oid, sim_key, false)


## B4b-3: po změně dveří / rozpočtu mimo lot_apply_action – překreslit uzly a v síti rozeslat snímek parcely.
func privacy_broadcast() -> void:
	if lot == null:
		return
	lot_sync_nodes()
	lot_changed.emit()
	if net != null and is_instance_valid(net) and net.has_method("broadcast_lot") and net.is_networked() and net.is_authority():
		net.broadcast_lot()


# ---------------------------------------------------------------- drby a pomluvy (vztahy (c))
# Adaptér mezi SimAgenty a GossipNetwork. Běží jen na autoritě (offline / server): hooky volá
# simulace postav, která na klientovi neběží. Klientům jde jen to, co postava řekne nahlas.

## Obsahová nastavení pro drby: psychika jen v plném režimu, pití jen se zapnutými závislostmi.
func gossip_content() -> Dictionary:
	var gs := get_node_or_null("/root/GameSettings")
	if gs == null:
		return {"mental_health": true, "addiction": true}
	return {"mental_health": gs.allows_conditions() and gs.mental_health_mode() == gs.MH_FULL,
		"addiction": gs.allows_addiction()}


static func _gossip01(v: Variant) -> float:
	if typeof(v) in [TYPE_FLOAT, TYPE_INT] and is_finite(float(v)):
		return clampf((float(v) + 1.0) * 0.5, 0.0, 1.0)
	return 0.5


## Profil postavy pro GossipNetwork: poctivost a extraverze (HEXACO), stigmatizace, vztahy a zášť podle klíčů.
func gossip_profile(s: Node) -> Dictionary:
	var rel := {}
	var grudge := {}
	for o in sims:
		if o == s or not is_instance_valid(o) or not o.has_method("command"):
			continue
		var k: String = SimAgent.memory_key(o)
		if s.relationships.has(o.sim_name):
			rel[k] = float(s.relationships[o.sim_name])
		var g: float = s.ledger.grudge(o.sim_name) if s.ledger != null else 0.0
		if g > 0.0:
			grudge[k] = g
	var hx: Dictionary = s.get("hexaco") if typeof(s.get("hexaco")) == TYPE_DICTIONARY else {}
	return {"key": SimAgent.memory_key(s), "honesty": _gossip01(hx.get("honesty", 0.0)),
		"extraversion": _gossip01(hx.get("extraversion", 0.0)),
		"agreeableness": _gossip01(hx.get("agreeableness", 0.0)),
		"stigma": clampf(Traits.sum_param(s.trait_profile, "stigma"), 0.0, 1.0), "rel": rel, "grudge": grudge}


func _gossip_sim(key: String) -> Node:
	if key == "":
		return null
	for o in sims:
		if is_instance_valid(o) and o.has_method("command") and SimAgent.memory_key(o) == key:
			return o
	return null


func _gossip_name(s: Node) -> void:
	gossip.set_name(SimAgent.memory_key(s), String(s.sim_name), String(s.grammar))


## Svědectví (hádka, urážka, ataka, opakované pití, pomoc). Vrací id drbu (0 = nic).
func gossip_observe(witness: Node, subject: Node, kind: String, sev_mult := 1.0, whom: Node = null) -> int:
	if gossip == null or witness == null or subject == null or not _gossip_authority():
		return 0
	_gossip_name(subject)
	_gossip_name(witness)
	return gossip.observe(SimAgent.memory_key(witness), SimAgent.memory_key(subject), kind,
		float(clock.total_minutes), gossip_content(), sev_mult, SimAgent.memory_key(whom) if whom != null else "")


func _gossip_authority() -> bool:
	if net == null or not is_instance_valid(net):
		return true
	return net.is_authority()


## Povedený rozhovor dvou postav: osobní zkušenost oslabí drby o tom druhém, pak každá strana může
## říct jeden drb a přítel může tomu druhému prozradit, co se o něm říká. Vrací události (pro testy).
func gossip_exchange(a: Node, b: Node) -> Array:
	var events: Array = []
	if gossip == null or a == null or b == null or not _gossip_authority():
		return events
	var now := float(clock.total_minutes)
	var content := gossip_content()
	for s in [a, b]:
		_gossip_name(s)
	gossip.contact(SimAgent.memory_key(a), SimAgent.memory_key(b))
	for pair in [[a, b], [b, a]]:
		# Jen sloupec posluchače (vztahy ostatních k němu) – O(n), ne celá matice (review Gemini).
		var listener: Node = pair[1]
		var lkey: String = SimAgent.memory_key(listener)
		var facts := {"rel": {}}
		for o in sims:
			if o != listener and is_instance_valid(o) and o.has_method("command") and o.relationships.has(listener.sim_name):
				facts["rel"][SimAgent.memory_key(o)] = {lkey: float(o.relationships[listener.sim_name])}
		var ex: Array = gossip.expose(gossip_profile(pair[0]), gossip_profile(pair[1]), now, content)
		for ev in ex:
			_apply_gossip_event(ev, now)
		events.append_array(ex)
		var sh: Array = gossip.share(gossip_profile(pair[0]), gossip_profile(pair[1]), now, content, facts)
		for ev in sh:
			_apply_gossip_event(ev, now)
		events.append_array(sh)
	return events


static func _rel_add(s: Node, other: Node, d: float) -> void:
	if s == null or other == null or d == 0.0:
		return
	var cur: float = float(s.relationships.get(other.sim_name, 0.0))
	var nv := clampf(cur + d, -100.0, 100.0)
	s.relationships[other.sim_name] = nv
	s.note_relationship_change(other, cur, nv)
	s._detail_dirty = true


func _apply_gossip_event(ev: Dictionary, now: float) -> void:
	match String(ev.get("type", "")):
		"shared":
			var teller := _gossip_sim(String(ev["teller"]))
			var listener := _gossip_sim(String(ev["listener"]))
			var subject := _gossip_sim(String(ev["subject"]))
			if teller == null or listener == null:
				return
			var line: String = gossip.line_for(int(ev["rid"]))
			if line != "":
				teller.say(line)
				listener.remember("Drb od: %s – %s" % [teller.first_name(), line])
			_rel_add(listener, subject, float(ev["delta_rel"]))
			_rel_add(listener, teller, float(ev["bond"]))
			if String(ev["kind"]) == "badmouth" and subject != null:
				listener.remember_social(subject, "grievance", clampf(0.5 * float(ev["belief"]), 0.05, 1.0), "told", "intended")
			# Drb o nevěře / flirtu se donesl k partnerovi subjektu → podezření (Infidelity). Víra = síla podnětu.
			if String(ev["kind"]) in ["cheating", "flirting"] and subject != null and dynamics != null \
					and dynamics.romance.partner_of(String(subject.sim_name)) == String(listener.sim_name):
				var whom := _gossip_sim(String(gossip.rumors.get(int(ev["rid"]), {}).get("whom", "")))
				var strength := 1.0 if String(ev["kind"]) == "cheating" else 0.4
				dynamics.infidelity.on_rumor(String(listener.sim_name), String(subject.sim_name), float(ev["belief"]) * strength,
					String(whom.sim_name) if whom != null else "", now, float(listener.ledger.trust_in(String(subject.sim_name))))
				listener._detail_dirty = true
			# Zrazený slyší drb o nevěře toho, kdo ho zradil (i když už spolu nejsou): rána se znovu otevře.
			if String(ev["kind"]) == "cheating" and subject != null and listener.has_method("betrayal_reminder"):
				listener.betrayal_reminder(subject, 0.1 * clampf(float(ev["belief"]), 0.0, 1.0))
			# Drb o penězích se donesl do domácnosti subjektu: tajemství se může provalit hned (28. 11.).
			# Obrana do hloubky (Gemini 28. 11.): i mimo share() respektuje nastavení obsahu (hazard = závislost).
			if subject != null and subject != listener and GossipNetwork.MONEY_SECRET_KINDS.has(String(ev["kind"])) \
					and GossipNetwork.content_ok(String(ev["kind"]), gossip_content()):
				if String(ev["kind"]) == "gambling":
					GamblingHooks.rumor_tip(self, listener, subject, float(ev["belief"]))
				else:
					HustleHooks.rumor_tip(self, listener, subject, float(ev["belief"]))
			var hx: Dictionary = teller.get("hexaco") if typeof(teller.get("hexaco")) == TYPE_DICTIONARY else {}
			# Pocit „dobrého drbu“ jen u běžných témat – za drb o psychice nebo pití hra nic neodměňuje.
			# Úmyslná pomluva soka (Rivalry) se neodměňuje vůbec.
			if not bool(ev.get("slander", false)) and _gossip01(hx.get("honesty", 0.0)) < 0.45 and String(GossipNetwork.KINDS[String(ev["kind"])]["content"]) == "":
				teller.add_joy_moodlet("drbani", "Dobrý drb", "stastny", 4.0, 90.0)
		"exposed":
			var informer := _gossip_sim(String(ev["informer"]))
			var subject := _gossip_sim(String(ev["subject"]))
			var source := _gossip_sim(String(ev["source"]))
			if informer == null or subject == null:
				return
			var sg := String(subject.grammar)
			informer.say("Hele… lidi o tobě něco povídají. %s to vědět." % ("Měli byste" if sg == "pl" else "Měl%s bys" % Gossip_G.past(sg)))
			_rel_add(subject, informer, float(ev["delta_informer"]))
			var sev := float(ev["sev"])
			var cfg: Dictionary = subject.mental_cfg()
			subject.mental.on_stressor("gossip", 4.0 + 8.0 * sev, cfg)
			if bool(ev["truth"]):
				subject.mood.add_moodlet("drb_stud", "Ví se to o mně", "smutny", -8.0 - 6.0 * sev, 360.0)
			else:
				subject.mood.add_moodlet("drb_pomluva", "Pomlouvají mě", "nastvany", -10.0 - 8.0 * sev, 360.0)
			if source != null and source != subject:
				_rel_add(subject, source, float(ev["delta_source"]))
				subject.ledger.on_hurt_by(source.sim_name, 8.0 + 14.0 * sev, now)
				subject.remember_social(source, "humiliation", clampf(sev * (0.7 if bool(ev["truth"]) else 1.0), 0.05, 1.0), "told", "intended")
				subject.remember("%s o mně roznáší řeči" % source.sim_name)
				# Rivalita oplátkou: kdo řeči vymyslel/začal, je sok naplno; kdo je jen přenesl, trochu.
				if dynamics != null and dynamics.get("rivalry") != null:
					if bool(ev.get("origin_known", false)):
						dynamics.rivalry.on_slander_exposed(String(subject.sim_name), String(source.sim_name), now)
					else:
						dynamics.rivalry.feel(String(subject.sim_name), String(source.sim_name), "status", 0.15, now)
		"confront":
			var subject := _gossip_sim(String(ev["subject"]))
			var accused := _gossip_sim(String(ev["accused"]))
			if subject == null or accused == null:
				return
			match String(ev["outcome"]):
				"admit":
					_rel_add(subject, accused, float(ev["delta_subject"]))
					subject.ledger.soften(accused.sim_name, 10.0)
					accused.ledger.on_hurt_other(subject.sim_name, float(ev["guilt"]))
					subject.remember_social(accused, "apology", 0.4)
					subject.add_joy_moodlet("drb_vyjasneno", "Vyjasnili jsme si to", "spokojeny", 5.0, 240.0)
					accused.mood.add_moodlet("drb_nacapan", "Načapali mě při drbech", "nesvuj", -5.0, 240.0)
					subject.remember("%s přiznal%s, že o mně mluvil%s" % [accused.sim_name,
						Gossip_G.past(String(accused.grammar)), Gossip_G.past(String(accused.grammar))])
				"deny":
					_rel_add(subject, accused, float(ev["delta_subject"]))
					_rel_add(accused, subject, float(ev["delta_accused"]))
					if float(ev["guilt"]) > 0.0:
						accused.ledger.on_hurt_other(subject.sim_name, float(ev["guilt"]))
					subject.remember_social(accused, "trust_breach", 0.35, "self", subject.interpret_intent(0.5))
					subject.mood.add_moodlet("drb_zapira", "Zapírá mi do očí", "nastvany", -6.0, 240.0)
				"escalate":
					pass  # hádku zpracuje SimAgent (_social_outcome "argue": vztahy, stres, svědci)
		"deny":
			var subject := _gossip_sim(String(ev["subject"]))
			var listener := _gossip_sim(String(ev["listener"]))
			if subject == null or listener == null:
				return
			match String(ev["outcome"]):
				"believed", "doubted":
					_rel_add(listener, subject, float(ev["delta_rel"]))
					if String(ev["outcome"]) == "believed":
						subject.add_joy_moodlet("drb_uveril", "Věří mi", "spokojeny", 3.0, 180.0)
				"caught":
					_rel_add(listener, subject, float(ev["delta_rel"]))
					if String(ev.get("kind", "")) == "panic":
						# Svědek ataky: zapírání je stud, ne podraz – žádná „zrada důvěry“ v paměti.
						subject.mood.add_moodlet("drb_vi_o_tom", "Ví o tom", "nesvuj", -3.0, 180.0)
					else:
						listener.remember_social(subject, "trust_breach", 0.5, "self", "intended")
						subject.mood.add_moodlet("drb_nevericnost", "Nevěří mi", "nesvuj", -4.0, 180.0)


## Postava podle zobrazovaného jména (sim_name), jen skutečné simulace (ne loutky). null = není.
func _sim_named(n: String) -> Node:
	if n == "":
		return null
	for o in sims:
		if is_instance_valid(o) and o.has_method("command") and String(o.sim_name) == n:
			return o
	return null


## Proč `a` teď nemůže pomlouvat svého soka před `l` ("" = může): self/no_rival/not_now/repeat. Jen autorita.
func rivalry_slander_block(a: Node, l: Node) -> String:
	if dynamics == null or gossip == null or a == null or l == null or not _gossip_authority():
		return "self"
	var sb: Dictionary = dynamics.rivalry.slander_block(String(a.sim_name), String(l.sim_name), float(clock.total_minutes))
	if String(sb["block"]) == "" and _sim_named(String(sb["rival"])) == null:
		return "no_rival"
	if String(sb["block"]) == "" and _slander_victim_capped(_sim_named(String(sb["rival"]))):
		return "victim_cap"
	return String(sb["block"])


## Sok, kterého by `a` pomlouval(a) před posluchačem `l` (null = žádný / nejde). Jen autorita.
func rivalry_slander_rival(a: Node, l: Node) -> Node:
	if dynamics == null or gossip == null or a == null or l == null or a == l or not _gossip_authority():
		return null
	var sb: Dictionary = dynamics.rivalry.slander_block(String(a.sim_name), String(l.sim_name), float(clock.total_minutes))
	return _sim_named(String(sb.get("rival", "")))


## (d) Souhlas s konflikty mezi hráči: smí `actor` udělat `action_id` vůči `other`?
## {"block": "" | "server" | "self" | "target", "text": hláška, "pvp": jde o konflikt dvou hráčů}.
## Pomluva se posuzuje podle OBĚTI (soka), ne podle posluchače. Offline / NPC: vždy povoleno.
func pvp_check(actor: Node, other: Node, action_id: String) -> Dictionary:
	var ok := {"block": "", "text": "", "pvp": false}
	if net == null or not net.is_networked() or actor == null or other == null:
		return ok
	if ServerRulesScript.action_tier(action_id) == ServerRulesScript.TIER_NONE:
		return ok
	var victim: Node = other
	if action_id == "slander_rival":
		victim = rivalry_slander_rival(actor, other)
		if victim == null:
			return ok
	elif action_id == "out_clinic":
		# Vynesení tajemství z polikliniky se posuzuje podle OBĚTI (soka), ne posluchače – jako pomluva.
		victim = clinic_secret_victim(actor, other)
		if victim == null:
			return ok
	var vname := String(victim.first_name()) if victim.has_method("first_name") else ""
	return net.pvp_check_nodes(String(actor.name), String(victim.name), action_id, vname)


## Proč `a` teď nemůže nabídnout `b` usmíření ("" = může): self/no_rivalry/not_now. Jen autorita.
func rivalry_hatchet_block(a: Node, b: Node) -> String:
	if dynamics == null or a == null or b == null or not _gossip_authority():
		return "self"
	return dynamics.rivalry.hatchet_block(String(a.sim_name), String(b.sim_name), float(clock.total_minutes))


## Pomluva soka (Rivalry + GossipNetwork). Volá simulace postavy `a` na začátku akce „Pomlouvá soka“;
## posluchač je `l`, soka vybírá autorita (nejsilnější rivalita mimo posluchače – klient ho nemůže podstrčit).
## Reakce posluchače: swayed (uvěří, vztah k sokovi klesne víc), doubted (napůl), saw_through (prokoukne:
## víra v drb se ztlumí, o autorovi si myslí hůř a může to oběti donést → odhalení, rivalita oplátkou).
## Vrací událost (repliky a testy): {"outcome", "block", "rival", "rid", "kind", "truth", "fabricated",
## "reported", "inputs", "reaction"}.
func rivalry_slander(a: Node, l: Node) -> Dictionary:
	if dynamics == null or gossip == null or a == null or l == null or a == l or not _gossip_authority():
		return {"outcome": "blocked", "block": "self", "rival": ""}
	var rv = dynamics.rivalry
	var now := float(clock.total_minutes)
	var sb: Dictionary = rv.slander_block(String(a.sim_name), String(l.sim_name), now)
	if String(sb["block"]) != "":
		return {"outcome": "blocked", "block": String(sb["block"]), "rival": String(sb["rival"])}
	var rival := _sim_named(String(sb["rival"]))
	if rival == null or rival == a or rival == l:
		return {"outcome": "blocked", "block": "no_rival", "rival": String(sb["rival"])}
	# Oběť patří hráči: strop pomluv o ní za herní den napříč všemi autory (SlanderPolicy, jen MP).
	if _slander_victim_capped(rival):
		return {"outcome": "blocked", "block": "victim_cap", "rival": String(rival.sim_name)}
	for s in [a, l, rival]:
		_gossip_name(s)
	var lkey: String = SimAgent.memory_key(l)
	var facts := {"rel": {}}
	if rival.relationships.has(l.sim_name):
		facts["rel"][SimAgent.memory_key(rival)] = {lkey: float(rival.relationships[l.sim_name])}
	var evs: Array = gossip.slander(gossip_profile(a), gossip_profile(l), SimAgent.memory_key(rival), now, gossip_content(), facts)
	if evs.is_empty():
		return {"outcome": "blocked", "block": "gossip", "rival": String(rival.sim_name)}
	var ev: Dictionary = evs[0]
	var rid := int(ev["rid"])
	var hx: Dictionary = l.get("hexaco") if typeof(l.get("hexaco")) == TYPE_DICTIONARY else {}
	var inputs: Dictionary = Rivalry.listener_inputs(float(l.relationships.get(a.sim_name, 0.0)),
		float(l.relationships.get(rival.sim_name, 0.0)), float(l.ledger.trust_in(String(rival.sim_name))),
		_gossip01(hx.get("honesty", 0.0)))
	var react: Dictionary = Rivalry.listener_reaction(rv.heat(String(a.sim_name), String(rival.sim_name), now), inputs)
	var outcome := String(react["outcome"])
	ev["slander"] = true
	# Posluchač patří JINÉMU hráči: AI za něj nerozhoduje, zda tomu uvěří – dopad se odloží a jeho vlastník
	# dostane soukromý verdikt (SlanderPolicy). Výsledek reakce AI slouží jen jako výchozí síla dopadu.
	var pol = _slander_policy()
	var l_owner := _net_owner(l)
	if pol != null and l_owner != 0 and l_owner != _net_owner(a):
		return _slander_open_verdict(pol, a, l, rival, ev, react, inputs, now)
	match outcome:
		"saw_through":
			gossip.doubt(lkey, rid, 0.3)
			ev["delta_rel"] = float(ev["delta_rel"]) * 0.2
			ev["bond"] = -(3.0 + 5.0 * float(react["attempt"]) + 2.0 * float(inputs["boundaries"]))
		"doubted":
			gossip.doubt(lkey, rid, 0.6)
			ev["delta_rel"] = float(ev["delta_rel"]) * 0.5
			ev["bond"] = minf(float(ev["bond"]), 0.0)
		_:
			# Zesílení „uvěřil(a)“ jde přes TENTÝŽ denní strop dvojice posluchač–oběť jako běžné drby (audit Gemini #3).
			if float(ev["delta_rel"]) < 0.0:
				var extra: float = gossip._cap_daily(lkey, SimAgent.memory_key(rival), float(ev["delta_rel"]) * float(react["impact"]), now)
				ev["delta_rel"] = float(ev["delta_rel"]) + extra
	_apply_gossip_event(ev, now)
	rv.note_slander(String(a.sim_name), String(l.sim_name), String(rival.sim_name), outcome, now)
	_slander_note_victim(rival, now)
	var reported := false
	if outcome == "saw_through":
		l.remember(("%s mi pomlouval(a) %s – neberu to" % [a.first_name(), rival.first_name()]).replace("(a)", Gossip_G.past(String(a.grammar))))
		l.remember_social(a, "trust_breach", 0.25, "self", "intended")
		if l.rng.randf() < Rivalry.report_p(inputs):
			var rep: Array = gossip.report_slander(lkey, SimAgent.memory_key(rival), SimAgent.memory_key(a), rid, now)
			for e in rep:
				_apply_gossip_event(e, now)
			reported = not rep.is_empty()
			if reported:
				rv.stats["reported"] += 1
	a._detail_dirty = true
	l._detail_dirty = true
	return {"outcome": outcome, "block": "", "rival": String(rival.sim_name), "rid": rid, "kind": String(ev["kind"]),
		"truth": bool(ev["truth"]), "fabricated": bool(ev["fabricated"]), "reported": reported,
		"inputs": inputs, "reaction": react}


# ---------------------------------------------------------------- pomluva přes hranici hráčů (SlanderPolicy)

## Peer, který postavu v MP ovládá (0 = nikdo / offline / bez sítě).
func _net_owner(s: Node) -> int:
	if s == null or net == null or not is_instance_valid(net) or not net.has_method("owner_peer_of"):
		return 0
	return int(net.owner_peer_of(String(s.name)))


## Politika pomluv mezi hráči – jen v síťové hře na autoritě, jinak null (offline chování beze změny).
func _slander_policy():
	if net == null or not is_instance_valid(net) or not net.has_method("is_networked") or not net.is_networked() \
			or not net.is_authority():
		return null
	return net.get("slander_policy")


## Je oběť (postava hráče) pro dnešek „vyčerpaná“? Strop platí jen pro postavy hráčů.
func _slander_victim_capped(rival: Node) -> bool:
	var pol = _slander_policy()
	return pol != null and rival != null and _net_owner(rival) != 0 \
		and pol.victim_capped(String(rival.name), float(clock.total_minutes))


func _slander_note_victim(rival: Node, now: float) -> void:
	var pol = _slander_policy()
	if pol != null and rival != null and _net_owner(rival) != 0:
		pol.note_victim(String(rival.name), now)


## Posluchač-hráč pomluvu slyšel: drb se mu předá (vzpomínka, replika), vztahy se zatím nemění a jeho
## vlastník dostane verdikt. Rivalita si pomluvu zapíše jako „doubted“ (předběžně; schéma Rivalry beze změny).
func _slander_open_verdict(pol, a: Node, l: Node, rival: Node, ev: Dictionary, react: Dictionary,
		inputs: Dictionary, now: float) -> Dictionary:
	var rv = dynamics.rivalry
	var rid := int(ev["rid"])
	var held := {"delta_rel": float(ev["delta_rel"]), "bond": float(ev["bond"])}
	ev["delta_rel"] = 0.0
	ev["bond"] = 0.0
	_apply_gossip_event(ev, now)
	rv.note_slander(String(a.sim_name), String(l.sim_name), String(rival.sim_name), "doubted", now)
	_slander_note_victim(rival, now)
	var data := {"author_node": String(a.name), "listener_node": String(l.name), "rival_node": String(rival.name),
		"author_name": String(a.first_name()), "rival_name": String(rival.first_name()), "line": gossip.line_for(rid),
		"rid": rid, "held": held, "impact": float(react["impact"]), "attempt": float(react["attempt"]),
		"boundaries": float(inputs.get("boundaries", 0.5))}
	var res: Dictionary = pol.open(String(l.name), data, now)
	for d in res["dropped"]:
		rivalry_slander_verdict(d, "default")
	var vid := int(res["vid"])
	if vid == 0:
		rivalry_slander_verdict({"vid": 0, "owner": String(l.name), "t": now, "data": data}, "default")
	else:
		net.slander_notify(String(l.name), "%s ti vykládá řeči o %s. Rozhodni v příkazech: věřit, nevěřit, nebo to říct." % [
			a.first_name(), rival.first_name()])
		net.slander_sync(String(l.name))
	l.remember(("%s mi vykládal(a) řeči o %s – musím si to rozmyslet" % [a.first_name(), rival.first_name()]).replace("(a)", Gossip_G.past(String(a.grammar))))
	a._detail_dirty = true
	l._detail_dirty = true
	return {"outcome": "pending", "block": "", "rival": String(rival.sim_name), "rid": rid, "kind": String(ev["kind"]),
		"truth": bool(ev["truth"]), "fabricated": bool(ev["fabricated"]), "reported": false,
		"inputs": inputs, "reaction": react, "vid": vid}


## Vyhodnotí verdikt posluchače-hráče (volá NetSession po ověření vlastnictví, nebo po vypršení lhůty).
## choice: believe = plný dopad (zesílení přes denní strop drbů jako „swayed“), dismiss = víra ×0,3 a horší
## vztah k autorovi, tell = jako dismiss + donesení oběti (odhalení zdroje, rivalita oplátkou), default =
## výchozí „napůl zapochyboval(a)“ (jako doubted). Chybí-li posluchač nebo sok, nic se nepoužije.
## Vrací {"ok", "reason", "choice", "reported"}.
func rivalry_slander_verdict(entry: Dictionary, choice: String) -> Dictionary:
	if gossip == null or dynamics == null or not _gossip_authority():
		return {"ok": false, "reason": "authority", "choice": choice, "reported": false}
	if not choice in ["believe", "dismiss", "tell", "default"]:
		return {"ok": false, "reason": "choice", "choice": choice, "reported": false}
	var d: Dictionary = entry.get("data", {}) if typeof(entry.get("data")) == TYPE_DICTIONARY else {}
	var l := _real_sim(String(d.get("listener_node", "")))
	var rival := _real_sim(String(d.get("rival_node", "")))
	var a := _real_sim(String(d.get("author_node", "")))
	if l == null or rival == null or l == rival:
		return {"ok": false, "reason": "gone", "choice": choice, "reported": false}
	var now := float(clock.total_minutes)
	var held: Dictionary = d.get("held", {}) if typeof(d.get("held")) == TYPE_DICTIONARY else {}
	var drel := float(held.get("delta_rel", 0.0))
	var bond := float(held.get("bond", 0.0))
	var rid := int(d.get("rid", 0))
	var lkey: String = SimAgent.memory_key(l)
	var skey: String = SimAgent.memory_key(rival)
	var reported := false
	match choice:
		"believe":
			var extra := 0.0
			if drel < 0.0:
				extra = gossip._cap_daily(lkey, skey, drel * clampf(float(d.get("impact", 0.0)), 0.0, 1.0), now)
			_rel_add(l, rival, drel + extra)
			if a != null:
				_rel_add(l, a, bond)
			l.remember("Věřím tomu, co se povídá o %s" % rival.first_name())
		"dismiss", "tell":
			gossip.doubt(lkey, rid, 0.3)
			_rel_add(l, rival, drel * 0.2)
			if a != null:
				_rel_add(l, a, -(3.0 + 5.0 * clampf(float(d.get("attempt", 0.0)), 0.0, 1.0)
					+ 2.0 * clampf(float(d.get("boundaries", 0.5)), 0.0, 1.0)))
				l.remember(("%s mi pomlouval(a) %s – neberu to" % [a.first_name(), rival.first_name()]).replace("(a)", Gossip_G.past(String(a.grammar))))
				l.remember_social(a, "trust_breach", 0.25, "self", "intended")
			if choice == "tell" and a != null:
				var rep: Array = gossip.report_slander(lkey, skey, SimAgent.memory_key(a), rid, now)
				for e in rep:
					_apply_gossip_event(e, now)
				reported = not rep.is_empty()
				if reported:
					dynamics.rivalry.stats["reported"] += 1
					if net != null and is_instance_valid(net) and net.has_method("slander_notify"):
						net.slander_notify(String(rival.name), ("%s ti prozradil(a), že o tobě %s vykládá řeči." % [
							l.first_name(), a.first_name()]).replace("(a)", Gossip_G.past(String(l.grammar))))
		_:
			gossip.doubt(lkey, rid, 0.6)
			_rel_add(l, rival, drel * 0.5)
			if a != null:
				_rel_add(l, a, minf(bond, 0.0))
	l._detail_dirty = true
	return {"ok": true, "reason": "", "choice": choice, "reported": reported}


## Skutečná simulace podle jména uzlu (ne loutka). null = není.
func _real_sim(node_name: String) -> Node:
	if node_name == "":
		return null
	for o in sims:
		if is_instance_valid(o) and o.has_method("command") and String(o.name) == node_name:
			return o
	return null


## Soukromé věty pro vlastníka postavy: co se o sobě dozvěděl(a) a od koho ty řeči šly.
func gossip_private_lines(s: Node) -> PackedStringArray:
	if gossip == null or s == null or not _gossip_authority():
		return PackedStringArray()
	var out: PackedStringArray = gossip.exposed_lines(SimAgent.memory_key(s))
	out.append_array(gossip.suspect_lines(SimAgent.memory_key(s)))
	return out


# ---------------------------------------------------------------- adaptivní hudba „Tíha“ (f, 27. 11. 2026 večer)
# Autorita spočítá pro postavu malý soukromý snapshot tlaku domácnosti (ScoreSnapshot); vlastníkovi jde v net_detail.
# Dopisy domů (upomínka, výzva k vystěhování, dopis z policie) zvednou počítadlo – klient podle změny zahraje cue.

const ScoreSnapshot := preload("res://scripts/sim/score_snapshot.gd")
## Testy / ladění: false = snapshot vždy prázdný (hudba domácnosti mlčí).
var score_enabled := true
var _score_letters := {}  # jméno postavy -> počet dopisů (jen běhový stav, neukládá se)


## Přišel dopis domů: adresátům (kdo ho doma uvidí) se zvedne počítadlo. Jen autorita.
func score_letter(who: Array) -> void:
	if not _gossip_authority():
		return
	for s in who:
		if s == null or not is_instance_valid(s) or not s.has_method("command"):
			continue
		var n := String(s.sim_name)
		_score_letters[n] = mini(int(_score_letters.get(n, 0)) + 1, ScoreSnapshot.MAX_LETTERS)
		s.set("_detail_dirty", true)
	if _score_letters.size() > 64:
		var alive := {}
		for s in sims:
			if is_instance_valid(s):
				alive[String(s.sim_name)] = true
		for k in _score_letters.keys():
			if not alive.has(k):
				_score_letters.erase(k)


## Snapshot tlaku pro postavu s (soukromý – jen autorita; jinde prázdný).
func score_snapshot(s: Node) -> Dictionary:
	if not score_enabled or s == null or not is_instance_valid(s) or not _gossip_authority() or not s.has_method("command"):
		return ScoreSnapshot.empty()
	return ScoreSnapshot.compute(self, s, int(_score_letters.get(String(s.sim_name), 0)))


## Stupeň napětí dvojice: 0 nic, 1 dusno, 2 studená válka (ColdWar). Jen autorita, jinak 0.
func cold_war_stage(a: Node, b: Node) -> int:
	if dynamics == null or a == null or b == null or not _gossip_authority():
		return 0
	return dynamics.cold_war.stage(String(a.sim_name), String(b.sim_name))


## Romantický stav dvojice: "" / "dating" / "partners" / "ex" (Romance). Jen autorita, jinak "".
func romance_status(a: Node, b: Node) -> String:
	if dynamics == null or a == null or b == null or not _gossip_authority():
		return ""
	return dynamics.romance.status(String(a.sim_name), String(b.sim_name))


## Proč `a` teď nemůže navrhnout tajnou schůzku `b` ("" = může): self/own_partner/free/no_spark/not_now.
func infidelity_date_block(a: Node, b: Node) -> String:
	if dynamics == null or a == null or b == null or not _gossip_authority():
		return "self"
	return dynamics.infidelity.date_block(String(a.sim_name), String(b.sim_name), dynamics.romance, float(clock.total_minutes))


## Proč `a` teď nemůže konfrontovat `b` kvůli nevěře ("" = může): self/not_partners/not_now. Jen autorita.
func infidelity_confront_block(a: Node, b: Node) -> String:
	if dynamics == null or a == null or b == null or not _gossip_authority():
		return "self"
	return dynamics.infidelity.confront_block(String(a.sim_name), String(b.sim_name), dynamics.romance, float(clock.total_minutes))


## Řádek „Vztah: …“ a soukromé věty o nevěře/podezření pro vlastníka postavy (HUD). Jen autorita, jinak [].
func relationship_lines(s: Node) -> PackedStringArray:
	var out := PackedStringArray()
	if dynamics == null or s == null or not _gossip_authority():
		return out
	var ro = dynamics.romance
	var now := float(clock.total_minutes)
	var me := String(s.sim_name)
	var p: String = ro.partner_of(me)
	if p != "":
		var first := p.split(" ")[0]
		var days := 0
		for e in ro.summary(now):
			if (String(e["a"]) == me and String(e["b"]) == p) or (String(e["b"]) == me and String(e["a"]) == p):
				days = int(float(e["days"]))
		var st: String = ro.status(me, p)
		out.append("Vztah: %s – %s (%s)" % ["vážný vztah" if st == "partners" else "randí", first,
			"od dneška" if days == 0 else ("%d %s" % [days, "den" if days == 1 else ("dny" if days < 5 else "dní")])])
	else:
		var ex := ""
		var best := -1.0e12
		for e in ro.summary(now):
			if String(e["status"]) != "ex" or not me in [String(e["a"]), String(e["b"])]:
				continue
			var other := String(e["b"]) if String(e["a"]) == me else String(e["a"])
			var since := now - float(e["days"]) * 1440.0
			if float(e["days"]) < 30.0 and since > best:
				best = since
				ex = other
		out.append("Vztah: bez partnera" + ((" (čerstvě po rozchodu: %s)" % ex.split(" ")[0]) if ex != "" else ""))
	out.append_array(dynamics.infidelity.private_lines(me, ro, now))
	if dynamics.get("rivalry") != null:
		out.append_array(dynamics.rivalry.private_lines(me, now))
	if dynamics.get("career") != null:
		out.append_array(CareerHooks.private_lines(self, s))
	if bills_enabled and dynamics.get("bills") != null:
		out.append_array(BillsHooks.private_lines(self, s))
	if gambling_active():
		out.append_array(GamblingHooks.private_lines(self, s))
	if hustle_active():
		out.append_array(HustleHooks.private_lines(self, s))
	if pub_active():
		out.append_array(PubHooks.private_lines(self, s))
		out.append_array(PubHooks.public_lines(self, s))
	if therapy_active():
		out.append_array(TherapyHooks.private_lines(self, s))
	if disclosure_active():
		out.append_array(DisclosureHooks.private_lines(self, s))
	if seen_active():
		out.append_array(SeenStruggleHooks.private_lines(self, s))
	if echo_active():
		out.append_array(ChapterEchoHooks.private_lines(self, s))
	if clinic_secret_active():
		out.append_array(ClinicSecretHooks.private_lines(self, s))
	if silence_active():
		out.append_array(LearnedSilenceHooks.private_lines(self, s))
	if _privacy_on():
		out.append_array(PrivacyHooks.private_lines(self, s))
	return out


## Proč `a` teď nemůže pozvat `b` na rande ("" = může): self/already/taken_self/not_now. Jen autorita.
func romance_ask_block(a: Node, b: Node) -> String:
	if dynamics == null or a == null or b == null or not _gossip_authority():
		return "self"
	return dynamics.romance.ask_block(String(a.sim_name), String(b.sim_name), float(clock.total_minutes))


## (c) Návrh mezi hráči (ProposalPolicy): co s návrhem `kind` postavy `a` postavě `b` jiného hráče.
## Vrací {"block": text odmítnutí ("" = smí), "auto": bool (výsledek je strukturálně daný – zadaný cíl,
## dotírání po opakovaném „ne“ – a dialog se neotevírá), "hint": soukromá nápověda JEN pro vlastníka `b`}.
## Nápověda nikdy neobsahuje čísla vztahů ani psychiky; jde jen hráči, jehož postavy se týká. Jen autorita.
func proposal_info(a: Node, b: Node, kind: String) -> Dictionary:
	var out := {"block": "", "auto": false, "hint": ""}
	if dynamics == null or a == null or b == null or a == b or not _gossip_authority():
		out["block"] = "Tohle teď nejde."
		return out
	var now := float(clock.total_minutes)
	var an := String(a.sim_name)
	var bn := String(b.sim_name)
	var romantic := kind in ["ask_out", "flirt", "secret_date"]
	if romantic:
		if not a.has_method("romance_profile") or not b.has_method("romance_profile") \
				or int(a.romance_profile().get("age", 0)) < 18 or int(b.romance_profile().get("age", 0)) < 18:
			out["block"] = "Tohle nejde."
			return out
		if not RomanceScript.fits(a.romance_profile(), b.romance_profile()):
			out["hint"] = "Tvoje postava k %s podle svého nastavení necítí přitažlivost." % a.first_name()
	var ro = dynamics.romance
	match kind:
		"ask_out":
			var rb: String = ro.ask_block(an, bn, now)
			if rb in ["self", "already", "taken_self"]:
				out["block"] = "Teď nemůžeš %s pozvat na rande." % b.first_name()
			elif rb == "not_now":
				out["block"] = "Na další pozvání %s je moc brzo." % b.first_name()
			elif ro.noes(an, bn, now) >= RomanceScript.PUSHY_NOES or ro.partner_of(bn) != "":
				out["auto"] = true
		"flirt":
			if ro.together(an, bn):
				out["auto"] = true
			elif String(InfidelityScript.betrayals(an, bn, ro).get(bn, "")) != "":
				out["hint"] = _join_hint(out["hint"], b.gendered("Jsi zadan{y} – opětovat by byla nevěra."))
		"secret_date":
			var db: String = dynamics.infidelity.date_block(an, bn, ro, now)
			match db:
				"":
					if String(InfidelityScript.betrayals(an, bn, ro).get(bn, "")) != "":
						out["hint"] = _join_hint(out["hint"], b.gendered("Jsi zadan{y} – byla by to nevěra."))
					else:
						out["hint"] = _join_hint(out["hint"], "%s je %s – byla by to nevěra na druhé straně." % [a.first_name(), a.gendered("zadan{y}")])
				"own_partner":
					out["block"] = "S %s spolu chodíte – tajit není co." % b.first_name()
				"free":
					out["block"] = "Nikdo z vás není zadaný – stačí pozvat na rande."
				"no_spark":
					out["block"] = "Mezi vámi zatím nejiskří."
				_:
					out["block"] = "Na další schůzku je moc brzo."
		"bury_hatchet":
			var hb: String = dynamics.rivalry.hatchet_block(an, bn, now) if dynamics.get("rivalry") != null else "self"
			if hb in ["self", "no_rivalry"]:
				out["block"] = "Mezi vámi žádná rivalita není."
			elif hb != "":
				out["block"] = "Na další pokus o usmíření je moc brzo."
		_:
			out["block"] = "Tohle nejde."
	return out


static func _join_hint(a: String, b: String) -> String:
	return b if a == "" else a + " " + b


## Smí `s` konfrontovat `other` kvůli drbům? (Ví z odhalení, že řeči šly od něj.) Jen autorita.
func gossip_can_confront(s: Node, other: Node) -> bool:
	if gossip == null or s == null or other == null or not _gossip_authority():
		return false
	return gossip.can_confront(SimAgent.memory_key(s), SimAgent.memory_key(other))


## Rozhovor o drbech (konfrontace zdroje / popření před posluchačem). Volá simulace postavy `a`
## na začátku akce; vrací událost (pro repliky a testy), dopady na vztahy aplikuje zde.
func gossip_talk(a: Node, b: Node, action_id: String) -> Dictionary:
	if gossip == null or a == null or b == null or a == b or not _gossip_authority():
		return {}
	var now := float(clock.total_minutes)
	_gossip_name(a)
	_gossip_name(b)
	var ev: Dictionary = {}
	match action_id:
		"confront_gossip":
			ev = gossip.confront(gossip_profile(a), gossip_profile(b), now)
		"deny_gossip":
			ev = gossip.deny(gossip_profile(a), gossip_profile(b), now, gossip_content())
	if not ev.is_empty():
		_apply_gossip_event(ev, now)
	return ev
	

func get_selected_sim():
	if sims.is_empty():
		return null
	return sims[selected % sims.size()]


## B5: ořez stěn. Vzniká vždy (registrace stěn je levná); sám se aktualizuje jen ve skutečném okně –
## headless běhy nic nekreslí a testy volají wall_cutaway.update() samy.
func _setup_wall_cutaway() -> void:
	wall_cutaway = Node3D.new()
	wall_cutaway.set_script(WallCutaway)
	wall_cutaway.name = "WallCutaway"
	wall_cutaway.auto_update = DisplayServer.get_name() != "headless"
	add_child(wall_cutaway)
	wall_cutaway.camera_provider = func():
		return camera_rig.get("camera") if camera_rig != null and is_instance_valid(camera_rig) else null
	wall_cutaway.focus_provider = cutaway_foci
	var gs := get_node_or_null("/root/GameSettings")
	if gs != null:
		wall_cutaway.set_mode(String(gs.get_value("wall_mode")))
		gs.changed.connect(func(key: String):
			if key == "wall_mode" and wall_cutaway != null:
				wall_cutaway.set_mode(String(gs.get_value("wall_mode"))))


## Ohniska ořezu: vybraná postava (jen když je doma ve světě – postava v práci je skrytá pod světem)
## a střed kamery na zemi (hráč se dívá do místnosti bez postavy).
func cutaway_foci() -> Array:
	var out: Array = []
	var s = get_selected_sim()
	if s != null and is_instance_valid(s) and s is Node3D and (s as Node3D).is_visible_in_tree():
		var p: Vector3 = (s as Node3D).global_position
		if p.y > -1.0 and p.y < 50.0:
			out.append(p)
	if camera_rig != null and is_instance_valid(camera_rig):
		out.append(camera_rig.global_position)
	return out


## Klávesa C: Ořez u postavy → Snížené → Plné. Volba se uloží do nastavení tohoto hráče.
func cycle_wall_mode() -> String:
	if wall_cutaway == null:
		return ""
	var next: String = WallCutaway.next_mode(wall_cutaway.mode)
	var gs := get_node_or_null("/root/GameSettings")
	if gs == null or not gs.set_value("wall_mode", next):
		wall_cutaway.set_mode(next)
	if hud != null:
		hud.show_notice("Stěny: " + String(WallCutaway.MODE_LABELS.get(wall_cutaway.mode, wall_cutaway.mode)))
	return wall_cutaway.mode


func _on_welcomed(my_sim: String) -> void:
	var s := find_sim(my_sim)
	if s != null:
		selected = sims.find(s)


func _on_memory(sim: Node3D, text: String) -> void:
	if not _test_mode and net_config.is_empty():
		print("[%s] %s: %s" % [clock.time_string(), sim.sim_name, text])


func _input(event: InputEvent) -> void:
	# Clear a gesture even if its mouse-up lands over the HUD. Deferred so
	# an unhandled release still has the original press location available.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_clear_world_mouse_gesture.call_deferred()


func _clear_world_mouse_gesture() -> void:
	_world_mouse_down = false
	_world_dragged = false


func _unhandled_input(event: InputEvent) -> void:
	# HUD and modal buttons get first chance; world clicks happen on release.
	# A drag pans the camera and must NOT activate furniture on mouse-up.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if Time.get_ticks_msec() - _last_touch_ms < 450:
			return
		if event.pressed:
			_world_mouse_down = true
			_world_mouse_down_at = event.position
			_world_dragged = false
		elif _world_mouse_down:
			if not _world_dragged and event.position.distance_to(_world_mouse_down_at) <= WORLD_CLICK_DRAG_PX:
				_pick_world_click(event.position)
			_clear_world_mouse_gesture()
		return
	if event is InputEventMouseMotion and _world_mouse_down:
		if event.position.distance_to(_world_mouse_down_at) > WORLD_CLICK_DRAG_PX:
			_world_dragged = true
	if event is InputEventScreenTouch and event.pressed:
		_last_touch_ms = Time.get_ticks_msec()
		_pick_world_click(event.position)
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE:
				net.request_speed(1 if clock.speed_index == 0 else 0)
			KEY_1:
				net.request_speed(1)
			KEY_2:
				net.request_speed(2)
			KEY_3:
				net.request_speed(3)
			KEY_4:
				net.request_speed(4)
			KEY_P:
				net.request_emergency_pause()
			KEY_F5:
				var saved: Dictionary = save_game("manual")
				if hud != null:
					hud.show_notice("Hra uložena." if saved.get("ok", false) else "Uložení selhalo: " + String(saved.get("reason", "")))
			KEY_F9:
				var slot := "manual" if event.shift_pressed else "autosave"
				var loaded: Dictionary = load_game(slot)
				if hud != null:
					hud.show_notice("Hra načtena." if loaded.get("ok", false) else "Načtení selhalo: " + String(loaded.get("reason", "")))
			KEY_TAB:
				if not sims.is_empty():
					selected = (selected + 1) % sims.size()
			KEY_F:
				var s = get_selected_sim()
				if s != null and camera_rig != null:
					camera_rig.focus_on(s.global_position)
			KEY_ENTER, KEY_KP_ENTER:
				if hud != null:
					hud.focus_chat()
			KEY_ESCAPE:
				if settings_menu != null:
					settings_menu.toggle()
			KEY_B:
				toggle_buy_mode()
			KEY_C:
				cycle_wall_mode()


## Mouse / touch world picking is a UI request, not a physics or authority shortcut.
func _pick_world_click(screen: Vector2) -> void:
	if camera_rig == null or hud == null or net == null:
		return
	if settings_menu != null and settings_menu.is_open():
		return
	var cam: Camera3D = camera_rig.get("camera") as Camera3D
	if cam == null:
		return
	var choice: Dictionary = WorldInteractionPicker.pick(cam, smart_objects, sims, screen)
	if choice.is_empty():
		return
	if String(choice.get("kind", "")) == "sim":
		var index: int = int(choice["index"])
		if index < 0 or index >= sims.size():
			return
		if net.mode == net.Mode.OFFLINE:
			selected = index
			hud.show_notice("Vybrána postava: " + String(sims[index].sim_name))
		elif String(sims[index].name) == String(net.my_sim):
			selected = index
		else:
			hud.show_notice("V multiplayeru můžeš ovládat jen svou postavu.")
	else:
		hud.open_world_object_actions(int(choice["index"]), Vector2i(screen))
	get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- headless test

func _run_headless_test(days: int) -> void:
	clock.running = false
	print("=== Life Simulator headless test: %d dní, %d postavy ===" % [days, sims.size()])
	var fccs_oracle = null
	if OS.get_cmdline_user_args().has("--fccs"):
		fccs_oracle = load("res://scripts/sim/fccs_oracle.gd").new()
		if fccs_oracle.init(sims):
			load("res://scripts/sim/sim_agent.gd").social_oracle = fccs_oracle
		else:
			fccs_oracle = null
	var min_avg := {}
	var min_need := {}
	var crit_minutes := {}
	for s in sims:
		min_avg[s.sim_name] = 100.0
		min_need[s.sim_name] = {}
		crit_minutes[s.sim_name] = 0
		for k in Needs.KEYS:
			min_need[s.sim_name][k] = 100.0
	var total := days * 1440
	var stress_hi := {}
	for s in sims:
		stress_hi[s.sim_name] = 0
	var start := Time.get_ticks_msec()
	for m in total:
		clock.advance(1.0)
		for s in sims:
			var n: String = s.sim_name
			if s.mental.stress > 85.0:
				stress_hi[n] += 1
			min_avg[n] = minf(min_avg[n], s.needs.average())
			for k in Needs.KEYS:
				min_need[n][k] = minf(min_need[n][k], s.needs.values[k])
				if s.needs.values[k] < 10.0:
					crit_minutes[n] += 1
		if _daily_stats and m % 1440 == 1439:
			for s2 in sims:
				var mm = s2.mental
				print("DAYSTAT|%d|%s|%.1f|%.1f|%.1f|%.3f|%.3f|%.3f|%d|%d|%s|%.1f|%d" % [m / 1440 + 1, s2.sim_name, s2.mood.value,
					mm.stress, mm.arousal, mm.dep.burden, mm.dep.hedonic, mm.dep.vigour, mm.panic_count, mm.dep.episode_count,
					mm.state_label(), s2.needs.average(), int(mm.coping_counts.get("drink", 0))])
		if m % 240 == 0:
			if day_night != null:
				day_night.update_cycle(clock.day_fraction())
			var line: PackedStringArray = []
			for s in sims:
				line.append("%s[%s|%s|%.0f]" % [s.sim_name.split(" ")[0], s.display_action(),
					Mood.emotion_label(s.mood.emotion), s.needs.average()])
			print("%s  %s" % [clock.time_string(), "  ".join(line)])
	var ms := Time.get_ticks_msec() - start
	print("--- Výsledky (%.0f ms, %.2f ms/herní hodinu) ---" % [ms, float(ms) / (days * 24.0)])
	var ds: Dictionary = dynamics.stats
	print("--- Domácnost ---")
	print("  rozhovory %d, hádky %d (%.0f %%), utnuto de-eskalací %d, stížnosti %d (z toho hádek %d)" % [
		ds["talks"], ds["argues"], 100.0 * dynamics.argue_rate(), ds["deescalated"], ds["complaint_talks"], ds["complaint_argues"]])
	print("  třenice %s | společné chvíle %s | události %s" % [JSON.stringify(ds["friction"]), JSON.stringify(ds["shared"]), JSON.stringify(ds["events"])])
	var mb := PackedStringArray()
	for k in ["good", "mid", "bad"]:
		var v: Array = ds["by_mood"][k]
		mb.append("%s %d (hádky %.0f %%)" % [k, v[0], 100.0 * v[1] / maxf(1.0, float(v[0]))])
	print("  hádky podle nálady: %s" % " | ".join(mb))
	if fccs_oracle != null:
		print(fccs_oracle.report())
		load("res://scripts/sim/sim_agent.gd").social_oracle = null
	var ok := true
	for s in sims:
		var n: String = s.sim_name
		var acts: PackedStringArray = []
		var total_actions := 0
		for id in s.action_counts:
			acts.append("%s×%d" % [id, s.action_counts[id]])
			total_actions += s.action_counts[id]
		var mins: PackedStringArray = []
		for k in Needs.KEYS:
			mins.append("%s %.0f" % [Needs.LABELS[k], min_need[n][k]])
		print("%s (%s)" % [n, Traits.labels(s.trait_ids)])
		print("  akce: %s" % ", ".join(acts))
		print("  min. potřeby: %s" % ", ".join(mins))
		print("  min. průměr: %.1f | minut v kritickém stavu: %d | nálada teď: %+.0f (%s)" % [
			min_avg[n], crit_minutes[n], s.mood.value, Mood.emotion_label(s.mood.emotion)])
		print("  vztahy: %s" % str(s.relationships))
		var mem_txt: PackedStringArray = []
		for e in s.memories.slice(-4):
			mem_txt.append(e["text"])
		print("  poslední vzpomínky: %s" % " | ".join(mem_txt))
		if total_actions < days * 10:
			print("  !! CHYBA: příliš málo akcí – postava se zasekla")
			ok = false
		if min_avg[n] < 20.0:
			print("  !! CHYBA: průměr potřeb klesl pod 20")
			ok = false
		if int(s.action_counts.get("sleep", 0)) + int(s.action_counts.get("sleep_sofa", 0)) + int(s.action_counts.get("sleep_floor", 0)) < days - 1:
			print("  !! CHYBA: postava téměř nespí")
			ok = false
		if int(s.action_counts.get("insult", 0)) > 0:
			print("  !! CHYBA: AI si sama vybrala akci jen pro hráče (urážka)")
			ok = false
		ok = _mental_report(s, days, stress_hi[n], days * 1440) and ok
	ok = _audio_report() and ok
	print("TEST %s" % ("OK" if ok else "SELHAL"))
	get_tree().quit(0 if ok else 1)


## Statistiky a sanity kontroly duševního stavu po headless simulaci.
func _mental_report(s, days: int, stress_hi_minutes: int, total_minutes: int) -> bool:
	var ok := true
	var m = s.mental
	var cop: PackedStringArray = []
	for id in m.coping_counts:
		cop.append("%s×%d" % [id, m.coping_counts[id]])
	print("  duševní stav: %s | stres %.0f | aktivace %.0f | citlivost %.2f | zvládnutelnost %.2f | ataky %d" % [
		m.state_label(), m.stress, m.arousal, m.sensitivity, m.mastery, m.panic_count])
	print("  copingy: %s | min. se stresem > 85: %d | myšlenek: %d" % [
		", ".join(cop) if not cop.is_empty() else "—", stress_hi_minutes, m.thoughts.size()])
	var dp = m.dep
	print("  deprese: zátěž %.2f | liking %.2f | vigour %.2f | pesimismus %.2f | epizod %d | váhání %d | omluv %d | křivdy %s | vina %s" % [
		dp.burden, dp.hedonic, dp.vigour, dp.pessimism, dp.episode_count, int(s.action_counts.get("hesitate", 0)),
		int(s.action_counts.get("apologize", 0)), _round_dict(s.ledger.grudges), _round_dict(s.ledger.guilt)])
	if dp.burden > 0.95:
		print("  !! CHYBA: depresivní zátěž v saturaci (systém se nevybíjí)")
		ok = false
	if int(s.action_counts.get("hesitate", 0)) > 0:
		print("  !! CHYBA: AI použila váhání (to je jen pro hráčovy příkazy)")
		ok = false
	if stress_hi_minutes > total_minutes * 0.25:
		print("  !! CHYBA: postava je přes čtvrtinu času v extrémním stresu (systém se nevybíjí)")
		ok = false
	if m.panic_count > days * 2:
		print("  !! CHYBA: příliš mnoho panických atak (%d za %d dní)" % [m.panic_count, days])
		ok = false
	if int(m.coping_counts.get("drink", 0)) > days * 2:
		print("  !! CHYBA: AI pije příliš často (%d×)" % int(m.coping_counts.get("drink", 0)))
		ok = false
	if m.conditions.is_empty() and m.panic_count > 0 and m.trait_vuln <= 0.0:
		print("  !! CHYBA: panická ataka u postavy bez predispozice")
		ok = false
	return ok


static func _round_dict(d: Dictionary) -> String:
	var parts: PackedStringArray = []
	for k in d:
		parts.append("%s %.0f" % [String(k).split(" ")[0], float(d[k])])
	return "{" + ", ".join(parts) + "}"


## Kontrola zvukového systému po headless simulaci.
func _audio_report() -> bool:
	var audio := get_node_or_null("/root/AudioManager")
	if audio == null:
		print("!! CHYBA: AudioManager chybí")
		return false
	var ok := true
	var WavLoader = load("res://scripts/audio/wav_loader.gd")
	var missing: PackedStringArray = []
	var checked := 0
	for f in ["music/rano", "music/den", "music/vecer", "music/noc", "music/melancholie",
			"sfx/amb_dawn", "sfx/amb_birds", "sfx/amb_crickets", "sfx/amb_wind",
			"sfx/sfx_shower", "sfx/sfx_tv", "sfx/sfx_stove", "sfx/sfx_treadmill",
			"sfx/ui_click", "sfx/ui_chime", "sfx/ui_conflict",
			"sfx/amb_fridge", "sfx/amb_traffic", "sfx/amb_neighbors", "sfx/layer_tension", "sfx/hit_door_slam",
			"sfx/vox_argue_a", "sfx/vox_argue_b", "sfx/vox_argue_rough_a", "sfx/vox_argue_rough_b"]:
		checked += 1
		if WavLoader.load_wav("res://audio/%s.wav" % f, true) == null:
			missing.append(f)
	var plan: PackedStringArray = []
	var saved: float = clock.total_minutes
	for h in [2, 6, 9, 13, 19, 23]:
		clock.total_minutes = floor(saved / 1440.0) * 1440.0 + h * 60.0
		var w: Dictionary = audio.ambience_weights(float(h))
		var loud := ""
		var best := 0.0
		for k in w:
			if w[k] > best:
				best = w[k]
				loud = k
		plan.append("%02d h: %s + %s" % [h, audio.choose_track(), loud])
	clock.total_minutes = saved
	print("--- Zvuk ---")
	print("  soubory: %d chybí %s" % [checked - missing.size(), str(missing)])
	print("  hudba/ambience podle času: %s" % " | ".join(plan))
	print("  3D zvuky objektů: spuštěno %d, zastaveno %d, aktivních %d" % [
		audio.stats["object_starts"], audio.stats["object_stops"], audio.active_object_sounds()])
	if not missing.is_empty():
		print("  !! CHYBA: chybí zvukové soubory")
		ok = false
	if audio.stats["object_starts"] < 5:
		print("  !! CHYBA: objekty skoro nezněly")
		ok = false
	if audio.stats["object_starts"] - audio.stats["object_stops"] != audio.active_object_sounds():
		print("  !! CHYBA: nesouhlasí počet aktivních zvuků")
		ok = false
	return ok


## Local controller entry points. No RPC is exposed until edit replication and
## authenticated ownership are implemented. A supplied peer ID is not authentication.
func read_character_edit(sim_node: String, peer_id: int = 1) -> Dictionary:
	if net == null or not net.is_authority() or peer_id != 1:
		return {"ok": false, "reason": "editing_unavailable"}
	# Listen-host may only edit their own authenticated player-created character.
	if net.is_networked() and (net.mode != net.Mode.HOST
			or not net.character_edit_apply_rpc_enabled
			or not net.server_can_edit_character(1, sim_node)):
		return {"ok": false, "reason": "editing_unavailable"}
	if find_sim(sim_node) == null or not _character_records.has(sim_node):
		return {"ok": false, "reason": "missing_character"}
	return {"ok": true, "data": _character_records[sim_node].to_dict(),
		"revision": _character_revisions[sim_node]}


## Only these sexuality preferences may change inside the locked identity
## group via the OFFLINE editor. Name/gender/grammar edits still need migration.
const OFFLINE_PRIVATE_SEXUAL_FIELDS := ["asexual", "aromantic",
	"sexual_attracted_to", "libido", "drive_dysregulation"]


func apply_character_edit(sim_node: String, candidate: Dictionary, expected_revision: int, peer_id: int = 1) -> Dictionary:
	var current := read_character_edit(sim_node, peer_id)
	if not current["ok"]:
		return current
	if expected_revision != current["revision"]:
		return {"ok": false, "reason": "conflict"}
	var before: Dictionary = current["data"]
	if candidate.get("uid") != before["uid"] or candidate.get("v") != before["v"]:
		return {"ok": false, "reason": "identity_changed"}
	# Name, gender and grammar edits need relationship/index migration. Only
	# specific *private* sexuality fields may be changed offline: never allow
	# replacing the identity group with arbitrary data or unknown keys.
	var identity: Variant = candidate.get("identity")
	if typeof(identity) != TYPE_DICTIONARY:
		return {"ok": false, "reason": "identity_edit_pending"}
	var existing: Dictionary = before["identity"]
	for key in existing:
		if key not in OFFLINE_PRIVATE_SEXUAL_FIELDS and identity.get(key) != existing[key]:
			return {"ok": false, "reason": "identity_edit_pending"}
	for key in identity:
		if not existing.has(key) and key not in OFFLINE_PRIVATE_SEXUAL_FIELDS:
			return {"ok": false, "reason": "identity_edit_pending"}
	var gs := get_node_or_null("/root/GameSettings")
	var mh: String = gs.mental_health_mode() if gs != null else "full"
	var result := Validator.validate(candidate, {"mode": "strict", "mental_health": mh})
	if not result["ok"]:
		return {"ok": false, "reason": "invalid", "errors": result["errors"]}
	var committed: Dictionary = _commit_validated_character_edit(sim_node, result["data"], expected_revision, result["warnings"], true)
	if net.mode == net.Mode.HOST and committed.get("ok", false) and committed.get("changed", false):
		net._server_broadcast_character_public_look(sim_node, int(committed["revision"]))
	return committed


# Server-INTERNAL entry point. Future RPC MUST derive sender from multiplayer,
# never from the payload. No await or user callback between recheck and commit.
func server_apply_character_edit(sender_peer_id: int, sim_node: Variant, expected_revision: Variant, wire_payload: Variant) -> Dictionary:
	if net == null:
		return {"ok":false,"reason":"unauthorized"}
	var prepared: Dictionary = net.server_prepare_character_edit(sender_peer_id, sim_node, expected_revision, wire_payload)
	if not prepared.get("ok", false):
		return prepared
	if not net.server_can_edit_character(sender_peer_id, sim_node):
		return {"ok":false,"reason":"unauthorized"}
	return _commit_validated_character_edit(String(sim_node), prepared["data"], int(expected_revision), prepared["warnings"])


# Server-only public snapshot for staged appearance replication. No identity-private,
# personality, mind, or owner-only data can be returned by public_snapshot().
func read_public_character_look(sim_node: String) -> Dictionary:
	if net == null or not net.is_authority() or not _character_records.has(sim_node):
		return {"ok":false}
	if not _character_revisions.has(sim_node) or find_sim(sim_node) == null:
		return {"ok":false}
	return {"ok":true, "revision":int(_character_revisions[sim_node]),
		"look":_character_records[sim_node].public_snapshot()}


# Trusted internal sink for strictly validated data, shared with offline Apply.
# Not RPC. Re-read canonical revision immediately before any live mutation.
func _commit_validated_character_edit(sim_node: String, after: Dictionary, expected_revision: int, warnings: Array, allow_private_sexuality: bool = false) -> Dictionary:
	if not _character_records.has(sim_node) or not _character_revisions.has(sim_node) or find_sim(sim_node) == null:
		return {"ok":false,"reason":"missing_character"}
	if _character_revisions[sim_node] != expected_revision:
		return {"ok":false,"reason":"conflict"}
	var before: Dictionary = _character_records[sim_node].to_dict()
	# Even a server-internal caller must not bypass network identity locking.
	if before["identity"] != after["identity"] and (not allow_private_sexuality
			or net == null or net.is_networked()):
		return {"ok": false, "reason": "identity_edit_pending"}
	if after == before:
		return {"ok": true, "revision": expected_revision, "changed": false}
	var sim = find_sim(sim_node)
	var character: Resource = _character_records[sim_node]
	character.set_from_dict(after)
	var snapshot: Dictionary = character.public_snapshot()
	if snapshot != sim.look:
		sim.look = snapshot
		if is_instance_valid(sim.visual):
			sim.visual.apply_look(snapshot)
		# C5-fin: editor mohl změnit výchozí sadu oblečení – kdo ji měl na sobě, přejde na novou.
		if sim.has_method("outfit_look_changed"):
			sim.outfit_look_changed()
	# Update current, private sexuality without resetting learned emotional/mental
	# history. Existing live consent becomes invalid whenever age or preferences
	# are edited; no consent is silently inherited from a draft.
	if before["identity"] != after["identity"] or before["body"].get("age") != after["body"].get("age"):
		var ident: Dictionary = after["identity"]
		var body: Dictionary = after["body"]
		sim.intimacy.revoke_consent("")
		sim.intimacy.interest.clear()
		sim.intimacy.configure({"age": body["age"],
			"asexual": ident["asexual"], "aromantic": ident["aromantic"],
			"sexual_attraction": ident["sexual_attracted_to"],
			"romantic_attraction": ident["attracted_to"],
			"libido": ident["libido"],
			"drive_dysregulation": ident["drive_dysregulation"]})
		sim.romance_group = sim.Romance.group_of(String(ident.get("gender_identity", "")))
		sim._detail_dirty = true
	# Wardrobe/body edits must not reset adaptive sensory state or mental history.
	if before["personality"] != after["personality"] or before["mind"] != after["mind"]:
		sim.apply_character_private(after, false)
		sim.mood.evaluate(sim.needs, sim.trait_profile, sim._extra_moodlets())
		sim._detail_dirty = true
		sim._update_net(0.0)
		sim._update_visual()
	_character_revisions[sim_node] += 1
	return {"ok": true, "revision": _character_revisions[sim_node], "changed": true,
		"warnings": warnings}