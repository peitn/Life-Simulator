extends Control
## C8 – hlavní menu Life Simulatoru: Pokračovat / Nová hra / Hrát s ostatními / Nastavení / Krizová pomoc / Konec.
##
## Tok: menu → (volitelně) tvorba postavy → hra. Menu NIC nesimuluje a nevytváří postavy ve světě – jen sestaví
## spouštěcí konfiguraci pro main.gd (Main.launch_config) a přepne scénu. Vlastní postava putuje do hry jako
## sdílecí kód LSC1 (stejná cesta jako `--character` z příkazové řádky):
##   * offline / hostitel: main.gd kód dekóduje lokálně a postavu znovu validuje (repair + nastavení obsahu),
##   * klient: kód jde serveru v hello; server ho validuje STRIKTNĚ podle SVÝCH nastavení obsahu a přidělí uid.
## Menu kód ověřuje dřív (strict + místní nastavení obsahu), aby hráč chybu viděl hned, ne až po připojení.
## Poslední vlastní postava se pamatuje jen lokálně (user://last_character.lsc, celá data vlastníka – nikdy se
## neposílá jinam než do hello, kde ji server stejně validuje).
##
## C8b (2. 12. 2026): škálování podle GameSettings.ui_scale (živě), explicitní focus graf pro klávesnici a
## gamepad, „Upravit postavu…“ (poslední postava v tvorbě), asynchronní stavba účesů/oblečení v menu a tvorba,
## která před potvrzením počká na dostavění náhledu.

signal launch_requested(cfg: Dictionary)

const Schema := preload("res://scripts/character/character_schema.gd")
const Validator := preload("res://scripts/character/character_validator.gd")
const CharacterCodec := preload("res://scripts/character/character_codec.gd")
const CharacterData := preload("res://scripts/character/character_data.gd")
const SaveGame := preload("res://scripts/save/game_save.gd")
const SavePaths := preload("res://scripts/save/save_paths.gd")
const Protocol := preload("res://scripts/net/net_protocol.gd")
const CreatorPanel := preload("res://scripts/ui/character_creator_panel.gd")
const SettingsMenu := preload("res://scripts/ui/settings_menu.gd")
const AssetLibrary := preload("res://scripts/assets/asset_library.gd")
const HairRig := preload("res://scripts/assets/hair_rig.gd")
const ClothingWardrobe := preload("res://scripts/assets/clothing_wardrobe.gd")

const MAIN_SCENE := "res://main.tscn"
const LAST_CHARACTER_FILE := "user://last_character.lsc"
const MAX_ADDRESS_LEN := 253

## C8b – škálování menu (stejné meze a krok jako GameSettings.ui_scale a EditorShell).
const SCALE_MIN := 0.8
const SCALE_MAX := 1.6
const SCALE_STEP := 0.1
const BASE_FONT := 16
## Nejmenší výška cíle pro klik, dotyk a gamepad (px při měřítku 1,0).
const MIN_TARGET := 32.0
## C8b – potvrzení tvorby v menu počká na dostavění náhledu (účes, oblečení) nejvýš tak dlouho.
const PREVIEW_WAIT_MAX_MS := 8000

## Volby postavy pro hru (Nová hra i Hrát s ostatními).
const CHAR_HOUSEHOLD := "household"   # bez vlastní postavy – převezmu postavu domácnosti
const CHAR_LAST := "last"             # poslední vlastní postava z tohoto počítače
const CHAR_NEW := "new"               # otevře tvorbu postavy
const CHAR_CODE := "code"             # vložený sdílecí kód LSC1

## Paleta (tlumená, filmová – stejná rodina barev jako HUD a editor).
const C_BG_TOP := Color(0.055, 0.065, 0.085)
const C_BG_BOTTOM := Color(0.11, 0.09, 0.085)
const C_PANEL := Color(0.09, 0.1, 0.125, 0.92)
const C_ACCENT := Color(0.86, 0.66, 0.42)
const C_TEXT := Color(0.9, 0.89, 0.86)
const C_DIM := Color(0.62, 0.63, 0.66)
const C_WARN := Color(1.0, 0.78, 0.5)

## Testy a nástroje: kam se ukládá a co se stane při spuštění. Prázdné = stejné pravidlo jako svět
## (SavePaths.offline_save_directory: domácnost osmi dospělých v okně → user://saves_extreme8, jinak user://saves).
var save_directory := ""
var last_character_path := LAST_CHARACTER_FILE
## Platný Callable → spuštění zavolá jen ho (testy). Jinak Main.launch_config + změna scény.
var launch_hook: Callable = Callable()
## Volitelné přepsání vlastností spouštěcí konfigurace (testy: izolované adresáře, bez HUD …).
var launch_overrides := {}
var show_first_run_warning := true
## C8b: menu zapne asynchronní stavbu účesů a oblečení (náhled v tvorbě se nezasekne). Výchozí jen ve
## skutečném okně; testy ji zapínají explicitně (a statický stav HairRig/ClothingWardrobe po sobě vrací).
var enable_async_assets := DisplayServer.get_name() != "headless"
## C8b: jak dlouho tvorba čeká na dostavění náhledu před potvrzením (testy zkracují).
var preview_wait_max_ms := PREVIEW_WAIT_MAX_MS

var _settings: Node = null
var _settings_menu: CanvasLayer = null
var _creator: Control = null
var _pending_mode := ""          # "offline" | "host" | "client" – kam vede tvorba postavy
var _last_code := ""
var _last_label := ""
var _has_autosave := false
var _confirm_new := false
var _confirm_new_at := 0
## Potvrzení přepsání rozehrané hry: druhý stisk musí přijít nejdřív po CONFIRM_MIN_MS (ne dvojklik)
## a nejpozději do CONFIRM_MAX_MS, jinak se znovu jen varuje.
const CONFIRM_MIN_MS := 400
const CONFIRM_MAX_MS := 10000

var _pages := {}
var _nav: VBoxContainer
var _continue_btn: Button
var _new_btn: Button
var _status: Label
var _new_choice: OptionButton
var _new_code: TextEdit
var _new_hint: Label
var _new_start: Button
var _new_edit: Button
var _online_choice: OptionButton
var _online_code: TextEdit
var _address: LineEdit
var _port: SpinBox
var _player_name: LineEdit
var _online_status: Label
var _join_btn: Button
var _host_btn: Button
var _online_edit: Button
var _online_edit_mode: OptionButton
## C8b: škálování a navigace.
var _theme := Theme.new()
var _scale := 1.0
var _page_buttons := {}          # stránka → tlačítko navigace, které ji otevírá
var _creator_is_edit := false


func _ready() -> void:
	name = "MainMenu"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_settings = get_node_or_null("/root/GameSettings")
	theme = _theme
	if enable_async_assets:
		_enable_async_assets()
	_load_last_character()
	_has_autosave = _detect_autosave()
	_build()
	_show_page("home")
	_settings_menu = CanvasLayer.new()
	_settings_menu.set_script(SettingsMenu)
	_settings_menu.layer = 20
	add_child(_settings_menu)
	if _settings != null and _settings.has_signal("changed"):
		_settings.changed.connect(_on_setting_changed)
	set_ui_scale(_read_scale())
	if show_first_run_warning and DisplayServer.get_name() != "headless":
		_settings_menu.show_first_run_warning()
	_focus_first.call_deferred()


## Účesy a kusy oblečení se poprvé staví ve vlákně – tvorba postavy v menu se při změně účesu nezasekne
## (synchronně 1–4 s). Stejné přepínače zapíná main.gd pro hru; tady jen dřív, už pro náhled v menu.
func _enable_async_assets() -> void:
	if not AssetLibrary.enabled:
		return
	HairRig.async_build = true
	ClothingWardrobe.async_load = true
	ClothingWardrobe.prewarm_async()


# ---------------------------------------------------------------- stav

## Složka offline uložení, kterou použije svět spuštěný z tohoto menu (Pokračovat i Nová hra).
func effective_save_directory() -> String:
	if save_directory != "":
		return save_directory
	return SavePaths.offline_save_directory(launch_overrides, OS.get_cmdline_user_args().has("--test"))


func _detect_autosave() -> bool:
	var sm = SaveGame.new(effective_save_directory())
	return bool(sm.load_slot("autosave").get("ok", false))


func has_autosave() -> bool:
	return _has_autosave


func _mh_mode() -> String:
	return _settings.mental_health_mode() if _settings != null else "full"


## Poslední vlastní postava: soubor se čte v opravném režimu s AKTUÁLNÍM nastavením obsahu
## (vypnutá témata → predispozice a traumata se zahodí) a hned se znovu zakóduje.
func _load_last_character() -> void:
	_last_code = ""
	_last_label = ""
	if not FileAccess.file_exists(last_character_path):
		return
	var f := FileAccess.open(last_character_path, FileAccess.READ)
	if f == null or f.get_length() > Schema.MAX_CODE_LEN * 2:
		return
	var raw := f.get_as_text().strip_edges()
	f.close()
	var r := CharacterCodec.decode_code(raw, {"mode": "repair", "mental_health": _mh_mode()})
	if not bool(r.get("ok", false)):
		return
	var strict := Validator.validate(r["data"], {"mode": "strict", "mental_health": _mh_mode()})
	if not bool(strict.get("ok", false)):
		return
	_last_code = CharacterCodec.encode_code(strict["data"])
	var cd := CharacterData.new()
	cd.set_from_dict(strict["data"])
	_last_label = Validator.display_safe(cd.display_name())


func last_character_code() -> String:
	return _last_code


func _save_last_character(code: String) -> void:
	_last_code = code
	var stored := _preserve_hidden_mind(code)
	var f := FileAccess.open(last_character_path, FileAccess.WRITE)
	if f == null:
		push_warning("Poslední postavu nejde uložit do %s" % last_character_path)
		return
	f.store_string(stored)
	f.close()
	var r := CharacterCodec.decode_code(code, {"mode": "repair", "mental_health": _mh_mode()})
	if bool(r.get("ok", false)):
		var cd := CharacterData.new()
		cd.set_from_dict(r["data"])
		_last_label = Validator.display_safe(cd.display_name())
		_refresh_last_labels()


## C8b (audit Gemini #3): při VYPNUTÝCH tématech se do hry posílá kód bez predispozic a traumat, ale soubor
## poslední postavy je hráčova vlastní data – úprava TÉŽE postavy (stejné uid) je nesmí trvale smazat jen proto,
## že jsou témata teď skrytá. Do souboru se proto vrátí původní skupina mind, pokud nový kód nese jen výchozí
## hodnoty. Jiná postava (jiné uid) nic nezdědí. Ve hře se soubor stejně čte s aktuálním nastavením obsahu.
func _preserve_hidden_mind(code: String) -> String:
	if _mh_mode() != "off" or not FileAccess.file_exists(last_character_path):
		return code
	var fo := FileAccess.open(last_character_path, FileAccess.READ)
	if fo == null or fo.get_length() > Schema.MAX_CODE_LEN * 2:
		return code
	var raw := fo.get_as_text().strip_edges()
	fo.close()
	var old := CharacterCodec.decode_code(raw, {"mode": "repair", "mental_health": "full"})
	var cur := CharacterCodec.decode_code(code, {"mode": "repair", "mental_health": "full"})
	if not bool(old.get("ok", false)) or not bool(cur.get("ok", false)):
		return code
	var od: Dictionary = old["data"]
	var nd: Dictionary = cur["data"]
	if String(od.get("uid", "")) == "" or String(od.get("uid", "")) != String(nd.get("uid", "")):
		return code
	var fs: Dictionary = Schema.fields("mind")
	for k in fs:
		if nd["mind"].get(k) != Schema.default_value(fs[k]):
			return code   # nová data mind (nemělo by se při off stát) – nic nepřepisovat
	nd["mind"] = (od["mind"] as Dictionary).duplicate(true)
	var v := Validator.validate(nd, {"mode": "strict", "mental_health": "full"})
	return CharacterCodec.encode_code(v["data"]) if bool(v.get("ok", false)) else code


## Ověří vložený nebo uložený kód stejně jako server (strict + nastavení obsahu). {"ok", "code"|"error"}
func check_code(code: String) -> Dictionary:
	var r := CharacterCodec.decode_code(code, {"mode": "strict", "mental_health": _mh_mode()})
	if not bool(r.get("ok", false)):
		var errs: Array = r.get("errors", [])
		return {"ok": false, "error": String(errs[0]) if not errs.is_empty() else "neplatný kód postavy"}
	return {"ok": true, "code": CharacterCodec.encode_code(r["data"]), "data": r["data"]}


# ---------------------------------------------------------------- stavba UI

func _build() -> void:
	var bg := TextureRect.new()
	bg.name = "Backdrop"
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var grad := Gradient.new()
	grad.set_color(0, C_BG_TOP)
	grad.set_color(1, C_BG_BOTTOM)
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_from = Vector2(0.2, 0.0)
	gt.fill_to = Vector2(0.8, 1.0)
	gt.width = 64
	gt.height = 64
	bg.texture = gt
	add_child(bg)
	# Jemná vinětace – světlo jako z okna v pozdním odpoledni.
	var glow := ColorRect.new()
	glow.name = "Glow"
	glow.color = Color(C_ACCENT.r, C_ACCENT.g, C_ACCENT.b, 0.035)
	glow.anchor_left = 0.55
	glow.anchor_right = 1.0
	glow.anchor_bottom = 1.0
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(glow)

	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 32)
	add_child(margin)
	# Při velkém písmu se obsah nemusí vejít na výšku – menu se pak posouvá, nic se neořízne.
	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	margin.add_child(scroll)
	var split := HFlowContainer.new()
	split.name = "Split"
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("h_separation", 28)
	split.add_theme_constant_override("v_separation", 18)
	scroll.add_child(split)

	var left := VBoxContainer.new()
	left.name = "Left"
	left.custom_minimum_size = Vector2(260, 0)
	left.add_theme_constant_override("separation", 10)
	split.add_child(left)
	var title := Label.new()
	title.name = "Title"
	title.text = "Life Simulator"
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", C_TEXT)
	left.add_child(title)
	var sub := Label.new()
	sub.name = "Subtitle"
	sub.text = "pracovní název · hra pro dospělé"
	sub.add_theme_color_override("font_color", C_DIM)
	left.add_child(sub)
	var rule := ColorRect.new()
	rule.name = "Rule"
	rule.color = C_ACCENT
	rule.custom_minimum_size = Vector2(96, 2)
	rule.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left.add_child(rule)
	_nav = VBoxContainer.new()
	_nav.name = "Nav"
	_nav.add_theme_constant_override("separation", 6)
	left.add_child(_nav)
	_continue_btn = _nav_button("Continue", "Pokračovat", _on_continue)
	_continue_btn.visible = _has_autosave
	_continue_btn.tooltip_text = "Načte automatické uložení domácnosti."
	_new_btn = _nav_button("NewGame", "Nová hra", _open_page.bind("new"))
	_page_buttons["new"] = _new_btn
	_page_buttons["online"] = _nav_button("Online", "Hrát s ostatními", _open_page.bind("online"))
	_nav_button("Settings", "Nastavení", _on_settings)
	_page_buttons["help"] = _nav_button("Help", "Potřebuješ pomoc?", _open_page.bind("help"))
	_nav_button("Quit", "Konec", func(): get_tree().quit())
	_status = Label.new()
	_status.name = "Status"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(260, 0)
	_status.add_theme_color_override("font_color", C_WARN)
	left.add_child(_status)

	var right := PanelContainer.new()
	right.name = "Content"
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.custom_minimum_size = Vector2(280, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = C_PANEL
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(20)
	sb.border_color = Color(C_ACCENT.r, C_ACCENT.g, C_ACCENT.b, 0.25)
	sb.border_width_left = 2
	right.add_theme_stylebox_override("panel", sb)
	split.add_child(right)
	var stack := VBoxContainer.new()
	stack.name = "Pages"
	right.add_child(stack)
	_pages["home"] = _build_home()
	_pages["new"] = _build_new()
	_pages["online"] = _build_online()
	_pages["help"] = _build_help()
	for k in _pages:
		stack.add_child(_pages[k])


func _nav_button(node_name: String, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.name = node_name
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.custom_minimum_size = Vector2(240, 44)
	b.add_theme_font_size_override("font_size", 18)
	b.pressed.connect(cb)
	_nav.add_child(b)
	return b


func _heading(parent: Control, text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 24)
	l.add_theme_color_override("font_color", C_ACCENT)
	parent.add_child(l)


func _text(parent: Control, text: String, color := C_TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


func _page(page_name: String) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.name = "Page_" + page_name
	v.add_theme_constant_override("separation", 10)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return v


func _build_home() -> VBoxContainer:
	var v := _page("home")
	_heading(v, "Vítej")
	_text(v, "Syrový, uvěřitelný život – dobré i špatné dny, vztahy, peníze, práce a psychika. "
		+ "Rozhodnutí mají následky. Citlivá témata můžeš kdykoli ztlumit nebo vypnout v Nastavení.")
	if _has_autosave:
		_text(v, "Máš rozehranou domácnost – „Pokračovat“ ji načte.", C_DIM)
	_text(v, "Linka první psychické pomoci 116 123 (nonstop, zdarma) · findahelpline.com", C_DIM)
	_text(v, "Ovládání: šipky nebo D-pad, Enter / A potvrdí, Esc / B zpět.", C_DIM)
	return v


func _character_choice(node_name: String, allow_household: bool) -> OptionButton:
	var o := OptionButton.new()
	o.name = node_name
	o.add_item("Vytvořit novou postavu")
	o.set_item_metadata(0, CHAR_NEW)
	if _last_code != "":
		o.add_item(_last_item_text())
		o.set_item_metadata(o.item_count - 1, CHAR_LAST)
	if allow_household:
		o.add_item("Bez vlastní postavy (převzít postavu domácnosti)")
		o.set_item_metadata(o.item_count - 1, CHAR_HOUSEHOLD)
	o.add_item("Vložit sdílecí kód postavy")
	o.set_item_metadata(o.item_count - 1, CHAR_CODE)
	o.custom_minimum_size.y = 36
	return o


func _last_item_text() -> String:
	return "Poslední vlastní postava: %s" % _last_label


## Po uložení upravené/nové postavy se jméno v nabídkách obnoví (položka přibude, když dřív nebyla).
func _refresh_last_labels() -> void:
	for o in [_new_choice, _online_choice]:
		if o == null:
			continue
		var found := false
		for i in o.item_count:
			if String(o.get_item_metadata(i)) == CHAR_LAST:
				o.set_item_text(i, _last_item_text())
				found = true
		if not found and _last_code != "":
			o.add_item(_last_item_text())
			var idx: int = o.item_count - 1
			o.set_item_metadata(idx, CHAR_LAST)
			# Nová položka hned za „Vytvořit novou postavu“, aby pořadí nabídky zůstalo stejné.
			var sel_meta := String(o.get_item_metadata(o.selected)) if o.selected >= 0 else CHAR_NEW
			var items: Array = []
			for i in o.item_count:
				items.append([o.get_item_text(i), o.get_item_metadata(i)])
			var last_item: Array = items.pop_back()
			items.insert(1, last_item)
			o.clear()
			for it in items:
				o.add_item(String(it[0]))
				o.set_item_metadata(o.item_count - 1, it[1])
			for i in o.item_count:
				if String(o.get_item_metadata(i)) == sel_meta:
					o.select(i)


func _code_box(node_name: String) -> TextEdit:
	var t := TextEdit.new()
	t.name = node_name
	t.placeholder_text = "LSC1…"
	t.custom_minimum_size = Vector2(0, 72)
	t.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	t.visible = false
	return t


func _build_new() -> VBoxContainer:
	var v := _page("new")
	_heading(v, "Nová hra")
	_text(v, "Začneš v domácnosti, kde už žijí další lidé – každý se svými zvyky, chybami a minulostí.")
	_new_choice = _character_choice("NewCharacterChoice", true)
	_new_choice.item_selected.connect(func(_i): _sync_choice_ui())
	v.add_child(_new_choice)
	_new_code = _code_box("NewCode")
	v.add_child(_new_code)
	_new_hint = _text(v, "", C_WARN)
	_new_hint.name = "NewHint"
	var row := HFlowContainer.new()
	row.name = "NewActions"
	row.add_theme_constant_override("h_separation", 10)
	row.add_theme_constant_override("v_separation", 8)
	v.add_child(row)
	_new_start = Button.new()
	_new_start.name = "StartNew"
	_new_start.text = "Začít"
	_new_start.custom_minimum_size = Vector2(200, 42)
	_new_start.pressed.connect(_on_start_new)
	row.add_child(_new_start)
	_new_edit = _edit_button("EditNew", _on_edit_last.bind("offline"))
	row.add_child(_new_edit)
	return v


## C8b: „Upravit postavu…“ – otevře poslední vlastní postavu v tvorbě (jen když je zvolená).
func _edit_button(node_name: String, cb: Callable) -> Button:
	var b := Button.new()
	b.name = node_name
	b.text = "Upravit postavu…"
	b.tooltip_text = "Otevře poslední vlastní postavu v tvorbě postavy; po potvrzení se uloží a hra začne."
	b.custom_minimum_size = Vector2(200, 42)
	b.visible = false
	b.pressed.connect(cb)
	return b


func _build_online() -> VBoxContainer:
	var v := _page("online")
	_heading(v, "Hrát s ostatními")
	_text(v, "Hostitel hraje a ostatní se k němu připojí. Server ověří každou postavu; ostatní hráči uvidí "
		+ "jen tvůj vzhled, jméno a oslovení – povahu, příběh ani zdraví ne.", C_DIM)
	var grid := GridContainer.new()
	grid.name = "OnlineGrid"
	grid.columns = 2
	v.add_child(grid)
	var l1 := Label.new()
	l1.text = "Jméno hráče"
	grid.add_child(l1)
	_player_name = LineEdit.new()
	_player_name.name = "PlayerName"
	_player_name.max_length = Protocol.MAX_NAME_LEN
	_player_name.placeholder_text = Protocol.DEFAULT_PLAYER_NAME
	_player_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(_player_name)
	var l2 := Label.new()
	l2.text = "Adresa serveru"
	grid.add_child(l2)
	_address = LineEdit.new()
	_address.name = "Address"
	_address.text = "127.0.0.1"
	_address.max_length = MAX_ADDRESS_LEN
	_address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(_address)
	var l3 := Label.new()
	l3.text = "Port"
	grid.add_child(l3)
	_port = SpinBox.new()
	_port.name = "Port"
	_port.min_value = 1024
	_port.max_value = 65535
	_port.step = 1
	_port.value = Protocol.DEFAULT_PORT
	grid.add_child(_port)
	_online_choice = _character_choice("OnlineCharacterChoice", true)
	_online_choice.item_selected.connect(func(_i): _sync_choice_ui())
	v.add_child(_online_choice)
	_online_code = _code_box("OnlineCode")
	v.add_child(_online_code)
	var row := HFlowContainer.new()
	row.name = "OnlineActions"
	row.add_theme_constant_override("h_separation", 10)
	row.add_theme_constant_override("v_separation", 8)
	v.add_child(row)
	_join_btn = Button.new()
	_join_btn.name = "Join"
	_join_btn.text = "Připojit se"
	_join_btn.custom_minimum_size = Vector2(180, 42)
	_join_btn.pressed.connect(_on_online.bind("client"))
	row.add_child(_join_btn)
	_host_btn = Button.new()
	_host_btn.name = "Host"
	_host_btn.text = "Hostovat hru"
	_host_btn.custom_minimum_size = Vector2(180, 42)
	_host_btn.pressed.connect(_on_online.bind("host"))
	row.add_child(_host_btn)
	# Úprava poslední postavy online: hráč zvolí, jestli pak hostuje, nebo se připojí.
	_online_edit_mode = OptionButton.new()
	_online_edit_mode.name = "EditOnlineMode"
	_online_edit_mode.add_item("…a připojit se")
	_online_edit_mode.set_item_metadata(0, "client")
	_online_edit_mode.add_item("…a hostovat")
	_online_edit_mode.set_item_metadata(1, "host")
	_online_edit_mode.visible = false
	_online_edit_mode.custom_minimum_size = Vector2(160, 42)
	_online_edit = _edit_button("EditOnline", _on_edit_last.bind("online"))
	row.add_child(_online_edit)
	row.add_child(_online_edit_mode)
	_online_status = _text(v, "", C_WARN)
	_online_status.name = "OnlineStatus"
	if not ClassDB.class_exists("ENetMultiplayerPeer"):
		_join_btn.disabled = true
		_host_btn.disabled = true
		_online_status.text = "Hra s ostatními v této verzi (web) není dostupná."
	return v


func _build_help() -> VBoxContainer:
	var v := _page("help")
	_heading(v, "Potřebuješ si s někým promluvit?")
	_text(v, "Hra zobrazuje i těžké chvíle. Když jsou těžké i ty tvoje, nejsi v tom sám ani sama.")
	var lines: Array = _settings.CRISIS_LINES if _settings != null else []
	for c in lines:
		_text(v, "• %s: %s (%s)" % [c[0], c[1], c[2]])
	var b := Button.new()
	b.name = "OpenHelpline"
	b.text = "Otevřít findahelpline.com"
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	b.pressed.connect(func(): OS.shell_open(_settings.HELPLINE_URL if _settings != null else "https://findahelpline.com"))
	v.add_child(b)
	return v


func _show_page(page: String) -> void:
	for k in _pages:
		_pages[k].visible = k == page
	_status.text = ""
	_confirm_new = false
	_sync_choice_ui()


## Otevření stránky z navigace: fokus jde rovnou do obsahu (klávesnice ani gamepad nemusí hledat cestu).
func _open_page(page: String) -> void:
	_show_page(page)
	_focus_page.call_deferred(page)


func _focus_page(page: String) -> void:
	if not is_inside_tree() or current_page() != page:
		return
	var f := page_focusables(page)
	if not f.is_empty():
		(f[0] as Control).grab_focus()
	elif _page_buttons.has(page):
		(_page_buttons[page] as Control).grab_focus()


func current_page() -> String:
	for k in _pages:
		if _pages[k].visible:
			return k
	return ""


func _choice(o: OptionButton) -> String:
	return String(o.get_item_metadata(o.selected)) if o.selected >= 0 else CHAR_NEW


func _sync_choice_ui() -> void:
	if _new_code == null:
		return
	_new_code.visible = _choice(_new_choice) == CHAR_CODE
	_online_code.visible = _choice(_online_choice) == CHAR_CODE
	_new_edit.visible = _choice(_new_choice) == CHAR_LAST and _last_code != ""
	var online_edit := _choice(_online_choice) == CHAR_LAST and _last_code != ""
	_online_edit.visible = online_edit
	_online_edit_mode.visible = online_edit
	_online_edit.disabled = _join_btn.disabled
	_online_edit_mode.disabled = _join_btn.disabled
	_new_start.text = "Vytvořit postavu…" if _choice(_new_choice) == CHAR_NEW else "Začít"
	_new_hint.text = ""
	if _has_autosave:
		_new_hint.text = "Rozehraná domácnost se při prvním uložení nové hry přepíše."
		if _confirm_new:
			_new_hint.text += " Stiskni znovu pro potvrzení."
	_wire_focus()


func _focus_first() -> void:
	if not is_inside_tree():
		return
	for b in _nav.get_children():
		if b is Button and b.visible and not b.disabled:
			b.grab_focus()
			return


# ---------------------------------------------------------------- C8b: navigace klávesnicí a gamepadem

## Ovladatelné prvky stránky v pořadí stromu (viditelné, povolené, s fokusem). U SpinBoxu fokus drží
## vnitřní LineEdit, proto se vrací ten.
func page_focusables(page: String) -> Array:
	var out: Array = []
	if not _pages.has(page):
		return out
	_collect_focusables(_pages[page], out)
	return out


func _collect_focusables(node: Node, out: Array) -> void:
	for c in node.get_children():
		var ctl := c as Control
		if ctl == null or not ctl.visible:
			continue
		if ctl is SpinBox:
			var le := (ctl as SpinBox).get_line_edit()
			if le != null and le.focus_mode != Control.FOCUS_NONE and le.editable:
				out.append(le)
			continue
		if ctl.focus_mode != Control.FOCUS_NONE and not (ctl is BaseButton and (ctl as BaseButton).disabled) \
				and not (ctl is Label) and not (ctl is ScrollBar):
			out.append(ctl)
			continue
		_collect_focusables(ctl, out)


func nav_buttons() -> Array:
	var out: Array = []
	for b in _nav.get_children():
		if b is Button and b.visible and not b.disabled:
			out.append(b)
	return out


## Explicitní graf fokusu: navigace nahoru/dolů cyklí, → vstoupí do stránky, ← se vrátí na tlačítko stránky;
## uvnitř stránky nahoru/dolů po prvcích v pořadí, Tab/Shift+Tab stejně. Graf se staví znovu při každé
## změně viditelnosti (stránka, volba postavy, kód, tlačítka úpravy).
func _wire_focus() -> void:
	if _nav == null:
		return
	var nav := nav_buttons()
	var page := current_page()
	var items := page_focusables(page)
	var entry: Control = items[0] if not items.is_empty() else null
	for i in nav.size():
		var b: Control = nav[i]
		var prev: Control = nav[(i - 1 + nav.size()) % nav.size()]
		var next: Control = nav[(i + 1) % nav.size()]
		b.focus_neighbor_top = b.get_path_to(prev)
		b.focus_neighbor_bottom = b.get_path_to(next)
		b.focus_neighbor_left = b.get_path_to(b)
		b.focus_neighbor_right = b.get_path_to(entry if entry != null else b)
		b.focus_previous = b.get_path_to(prev)
		b.focus_next = b.get_path_to(next if (entry == null or i < nav.size() - 1) else entry)
	var back: Control = _page_buttons.get(page)
	if back == null or not back.visible:
		back = nav[0] if not nav.is_empty() else null
	for i in items.size():
		var c: Control = items[i]
		var prev_c: Control = items[i - 1] if i > 0 else c
		var next_c: Control = items[i + 1] if i < items.size() - 1 else c
		c.focus_neighbor_top = c.get_path_to(prev_c)
		c.focus_neighbor_bottom = c.get_path_to(next_c)
		if back != null:
			c.focus_neighbor_left = c.get_path_to(back)
		c.focus_previous = c.get_path_to(items[i - 1] if i > 0 else (back if back != null else c))
		c.focus_next = c.get_path_to(items[i + 1] if i < items.size() - 1 else (nav[0] if not nav.is_empty() else c))


func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(_creator) or (_settings_menu != null and _settings_menu.is_open()):
		return
	if event.is_action_pressed("ui_cancel") and current_page() != "home":
		var back: Control = _page_buttons.get(current_page())
		_show_page("home")
		if back != null and back.visible:
			back.grab_focus()
		else:
			_focus_first()
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- C8b: škálování

func _read_scale() -> float:
	if _settings != null and _settings.has_method("get_value"):
		var v: Variant = _settings.get_value("ui_scale")
		if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
			return float(v)
	return 1.0


func ui_scale() -> float:
	return _scale


## Velikost písma a cílů v menu podle měřítka (0,8–1,6). Původní hodnoty se pamatují v meta, takže
## opakované přepnutí nic nenafukuje. Tvorba postavy má vlastní škálování (EditorShell) – sem nepatří.
func set_ui_scale(value: float) -> float:
	if not is_finite(value):
		value = 1.0
	_scale = clampf(snappedf(value, SCALE_STEP), SCALE_MIN, SCALE_MAX)
	_theme.default_font_size = roundi(BASE_FONT * _scale)
	for c in get_children():
		if c == _creator or c == _settings_menu:
			continue
		_scale_tree(c)
	_wire_focus()
	return _scale


func _scale_tree(node: Node) -> void:
	if node == _creator or node == _settings_menu:
		return
	var c := node as Control
	if c != null:
		if not c.has_meta("_mm_font"):
			c.set_meta("_mm_font", c.get_theme_font_size("font_size") if c.has_theme_font_size_override("font_size") else 0)
		var bf: int = int(c.get_meta("_mm_font"))
		if bf > 0:
			c.add_theme_font_size_override("font_size", roundi(bf * _scale))
		if not c.has_meta("_mm_min"):
			c.set_meta("_mm_min", c.custom_minimum_size)
		var base: Vector2 = c.get_meta("_mm_min")
		var target := base * _scale
		if c is BaseButton or c is LineEdit or c is SpinBox:
			target.y = maxf(target.y, roundf(MIN_TARGET * _scale))
		c.custom_minimum_size = Vector2(roundf(target.x), roundf(target.y))
	for ch in node.get_children():
		_scale_tree(ch)


func _on_setting_changed(key: String) -> void:
	if key == "ui_scale":
		set_ui_scale(_read_scale())
	elif key == "mental_health":
		# Nastavení obsahu se změnilo: poslední postava se znovu načte se správným filtrem.
		_load_last_character()
		_refresh_last_labels()
		_sync_choice_ui()


# ---------------------------------------------------------------- akce

func _on_settings() -> void:
	if _settings_menu != null:
		_settings_menu.toggle()


func _on_continue() -> void:
	if not _has_autosave:
		_status.text = "Žádná rozehraná domácnost tu není."
		return
	_launch({"mode": "offline", "autoload": true})


func _on_start_new() -> void:
	if not _confirm_overwrite():
		return
	_start_with_choice("offline", _choice(_new_choice), _new_code.text)


## Přepsání rozehrané hry: první stisk jen varuje, vědomý druhý (0,4–10 s) potvrdí. true = smí se pokračovat.
func _confirm_overwrite() -> bool:
	if not _has_autosave:
		return true
	var now := Time.get_ticks_msec()
	var waited := now - _confirm_new_at
	if not _confirm_new or waited > CONFIRM_MAX_MS:
		_confirm_new = true
		_confirm_new_at = now
		_sync_choice_ui()
		return false
	if waited < CONFIRM_MIN_MS:
		return false   # dvojklik se nepočítá jako vědomé potvrzení
	_confirm_new = false
	return true


## C8b: úprava poslední vlastní postavy v tvorbě. Offline platí stejné potvrzení přepsání jako u Nové hry,
## klient nejdřív ověří adresu (ať se upravená postava neztratí na chybné adrese).
func _on_edit_last(page: String) -> void:
	var mode := "offline"
	if page == "online":
		mode = String(_online_edit_mode.get_item_metadata(_online_edit_mode.selected)) if _online_edit_mode.selected >= 0 else "client"
		_online_status.text = ""
	if _last_code == "":
		_report(mode, "Poslední postava už není k dispozici.")
		return
	if mode == "client":
		var problem := address_problem(_address.text.strip_edges())
		if problem != "":
			_online_status.text = problem
			return
	if mode == "offline" and not _confirm_overwrite():
		return
	# Opravný režim s AKTUÁLNÍM nastavením obsahu: při vypnutých tématech se traumata a predispozice nenačtou.
	var r := CharacterCodec.decode_code(_last_code, {"mode": "repair", "mental_health": _mh_mode()})
	if not bool(r.get("ok", false)):
		_report(mode, "Poslední postavu nejde otevřít.")
		return
	_open_creator(mode, r["data"])


func _on_online(mode: String) -> void:
	_online_status.text = ""
	if mode == "client":
		var addr := _address.text.strip_edges()
		var problem := address_problem(addr)
		if problem != "":
			_online_status.text = problem
			return
	_start_with_choice(mode, _choice(_online_choice), _online_code.text)


## Adresa: hostname, IPv4 nebo IPv6 (bez portu – port má vlastní pole). "" = v pořádku.
static func address_problem(addr: String) -> String:
	if addr.is_empty():
		return "Zadej adresu serveru."
	if addr.length() > MAX_ADDRESS_LEN:
		return "Adresa serveru je příliš dlouhá."
	for c in addr:
		if not (c in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-:[]"):
			return "Adresa obsahuje nepovolený znak."
	return ""


func _start_with_choice(mode: String, choice: String, pasted: String) -> void:
	match choice:
		CHAR_NEW:
			_open_creator(mode)
		CHAR_LAST:
			if _last_code == "":
				_report(mode, "Poslední postava už není k dispozici.")
				return
			var r := check_code(_last_code)
			if not bool(r["ok"]):
				_report(mode, "Poslední postavu nejde použít: %s" % r["error"])
				return
			_launch(_mode_config(mode, String(r["code"]), r["data"]))
		CHAR_CODE:
			var r2 := check_code(pasted)
			if not bool(r2["ok"]):
				_report(mode, "Kód postavy nejde použít: %s" % r2["error"])
				return
			_save_last_character(String(r2["code"]))
			_launch(_mode_config(mode, String(r2["code"]), r2["data"]))
		_:
			_launch(_mode_config(mode, "", {}))


func _report(mode: String, text: String) -> void:
	if mode == "offline":
		_new_hint.text = text
	else:
		_online_status.text = text


func _mode_config(mode: String, code: String, data: Dictionary) -> Dictionary:
	var cfg := {"mode": mode, "character": code}
	if mode == "offline":
		# Nová hra začíná čerstvou domácností – rozehranou nenačítá (přepíše ji až první uložení).
		cfg["autoload"] = false
		return cfg
	var pname := Protocol.sanitize_name(_player_name.text) if _player_name.text.strip_edges() != "" else ""
	if pname == "" and not data.is_empty():
		pname = Protocol.sanitize_name(String(data.get("identity", {}).get("first_name", "")))
	cfg["name"] = pname
	cfg["port"] = int(_port.value)
	if mode == "client":
		cfg["address"] = _address.text.strip_edges()
	return cfg


# ---------------------------------------------------------------- tvorba postavy

func _open_creator(mode: String, initial := {}) -> void:
	if is_instance_valid(_creator):
		return
	_pending_mode = mode
	_creator_is_edit = not initial.is_empty()
	var c := CreatorPanel.new()
	c.submit_handler = _on_character_submitted
	c.initial_data = initial
	c.wait_for_preview = true
	c.preview_wait_max_ms = preview_wait_max_ms
	c.title_text = "Upravit postavu" if _creator_is_edit else "Vytvořit postavu"
	c.info_text = ("Tvoje postava vstoupí do domácnosti. " if mode == "offline" else "Postava se po připojení pošle serveru, který ji ověří. ") \
		+ "Rod, identita, tělo, vzhled i povaha jsou nezávislé."
	var verb := "Uložit" if _creator_is_edit else "Vytvořit"
	c.create_text = verb + (" a hrát" if mode == "offline" else (" a hostovat" if mode == "host" else " a připojit se"))
	c.closed.connect(_on_creator_closed)
	_creator = c
	add_child(c)


func creator() -> Control:
	return _creator if is_instance_valid(_creator) else null


func pending_mode() -> String:
	return _pending_mode


## Volá tvůrce postavy při potvrzení. Koncept se ověří STRIKTNĚ s místním nastavením obsahu; hra ho dostane
## jako sdílecí kód (main.gd / server ho validují znovu – menu není autorita).
func _on_character_submitted(draft: Dictionary) -> Dictionary:
	if typeof(draft) != TYPE_DICTIONARY:
		return {"ok": false, "reason": "invalid"}
	var r := Validator.validate(draft.duplicate(true), {"mode": "strict", "mental_health": _mh_mode()})
	if not bool(r.get("ok", false)):
		return {"ok": false, "reason": "invalid", "errors": r.get("errors", [])}
	var code := CharacterCodec.encode_code(r["data"])
	if code.length() > Schema.MAX_CODE_LEN:
		return {"ok": false, "reason": "too_large"}
	_save_last_character(code)
	_launch.call_deferred(_mode_config(_pending_mode, code, r["data"]))
	return {"ok": true}


func _on_creator_closed(_created: bool) -> void:
	_creator = null
	_creator_is_edit = false
	_focus_first.call_deferred()


# ---------------------------------------------------------------- spuštění

func _launch(cfg: Dictionary) -> void:
	# Pokračovat / nová hra musí číst a ukládat tam, kde menu hledalo autosave – složka se předává
	# vždy výslovně, aby ji svět neodvozoval znovu jinak (QA ChatGPT #665).
	for k in launch_overrides:
		cfg[k] = launch_overrides[k]
	if String(cfg.get("mode", "")) == "offline":
		cfg["save_directory"] = effective_save_directory()
	cfg["from_menu"] = true
	launch_requested.emit(cfg)
	if launch_hook.is_valid():
		launch_hook.call(cfg)
		return
	var MainScript = load("res://main.gd")
	MainScript.launch_config = cfg
	get_tree().change_scene_to_file(MAIN_SCENE)
