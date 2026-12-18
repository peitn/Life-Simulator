extends CanvasLayer
## Menu (Esc): nastavení obsahu, obsahové varování a krizová pomoc.
## Při prvním spuštění ukáže obsahové varování s odkazy na pomoc; hráč může citlivá témata
## rovnou ztlumit nebo vypnout. Hodnoty ukládá GameSettings (user://settings.cfg).

const GS_PATH := "/root/GameSettings"
const NeuralVoice := preload("res://scripts/audio/neural_voice.gd")
const Rules := preload("res://scripts/net/server_rules.gd")
const VOICE_IDS := ["wordless", "tts", "tts_neural", "off"]

var _settings: Node
var _root: Control
var _warning: PanelContainer
var _menu: PanelContainer
var _mh: OptionButton
## (c) Předsudky kvůli identitě (coming out: odmítnutí, vyzrazení).
var _prejudice: OptionButton
const PREJ_IDS := ["full", "muted", "off"]
var _thoughts: OptionButton
var _fx: CheckBox
var _fx_strength: HSlider
var _addiction: CheckBox
var _profanity: CheckBox
var _voices: OptionButton
var _audio_enabled: CheckBox
var _sh_ed: CheckBox
var _adult_intimacy: CheckBox
var _crowd: OptionButton
var _adaptive_music: CheckBox
var _body_change: CheckBox
## (e) Filmový obraz a přístupnost kamery (PsycheCinema).
var _film: CheckBox
var _reduce_motion: CheckBox
## (f) Zvuk podle psychiky (PsycheSound).
var _psyche_sound: OptionButton
const PSYCHE_SOUND_IDS := ["full", "soft", "off"]
var _walls: OptionButton
## (d) Konflikty s jinými hráči (moje volba) a strop serveru (jen když hostuji).
var _pvp: OptionButton
var _server_pvp: OptionButton
const PVP_IDS := ["off", "soft", "open"]
var _ui_scale: HSlider
var _ui_scale_label: Label
var _syncing := false
## (d) Sekce „Server a hráči“: pravidla serveru, moje potvrzená ochrana, rozsah voleb podle režimu sítě.
var _net: Node = null
var _server_box: VBoxContainer
var _server_title: Label
var _server_text: Label
var _scope_notes := {}
var _intro: Label
var _tick := 0.0


func _exit_tree() -> void:
	_disconnect_net()


func _ready() -> void:
	layer = 20
	_settings = get_node_or_null(GS_PATH)
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_build_menu()
	_build_warning()
	_menu.visible = false
	_warning.visible = false
	_root.resized.connect(_layout_panels)
	_layout_panels()


func is_open() -> bool:
	return _menu.visible or _warning.visible


func toggle() -> void:
	if _warning.visible:
		return
	_menu.visible = not _menu.visible
	if _menu.visible:
		_sync_from_settings()
		refresh_server_section()


## Varování při prvním spuštění (dokud ho hráč nepotvrdí).
func show_first_run_warning() -> void:
	if _settings == null or bool(_settings.get_value("warning_ack")):
		return
	_warning.visible = true


# ---------------------------------------------------------------- stavba UI

func _panel(width: float) -> PanelContainer:
	var p := PanelContainer.new()
	p.set_anchors_preset(Control.PRESET_CENTER)
	p.set_meta("preferred_width", width)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.08, 0.1, 0.96)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(18)
	p.add_theme_stylebox_override("panel", sb)
	_root.add_child(p)
	return p


## Keep the actual hit areas inside the viewport on phones and after resizing.
## Content is scrollable, but warning confirmation buttons stay visible.
func _layout_panels() -> void:
	if _root == null:
		return
	var view := _root.size
	if view.x <= 0.0 or view.y <= 0.0:
		return
	for panel in [_menu, _warning]:
		if panel == null:
			continue
		var w := minf(float(panel.get_meta("preferred_width", 600.0)), maxf(1.0, view.x - 24.0))
		var h := minf(660.0, maxf(1.0, view.y - 24.0))
		panel.offset_left = -w * 0.5
		panel.offset_right = w * 0.5
		panel.offset_top = -h * 0.5
		panel.offset_bottom = h * 0.5


func _label(text: String, size := 14, color := Color(0.92, 0.92, 0.92)) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _crisis_box() -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_child(_label("Potřebuješ si s někým promluvit?", 16, Color(1.0, 0.85, 0.55)))
	var lines: Array = _settings.CRISIS_LINES if _settings != null else []
	for c in lines:
		v.add_child(_label("• %s: %s (%s)" % [c[0], c[1], c[2]], 14))
	var b := Button.new()
	b.text = "Otevřít findahelpline.com"
	b.pressed.connect(func(): OS.shell_open(_settings.HELPLINE_URL if _settings != null else "https://findahelpline.com"))
	v.add_child(b)
	return v


func _build_warning() -> void:
	_warning = _panel(640)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_warning.add_child(v)
	var scroll := ScrollContainer.new()
	scroll.name = "WarningScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = 80.0
	v.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 10)
	scroll.add_child(content)
	content.add_child(_label("Upozornění k obsahu", 22, Color(1.0, 0.8, 0.45)))
	content.add_child(_label(_settings.CONTENT_WARNING if _settings != null else "", 14))
	content.add_child(_crisis_box())
	var actions := VBoxContainer.new()
	actions.name = "WarningActions"
	actions.add_theme_constant_override("separation", 5)
	v.add_child(actions)
	var ok := Button.new()
	ok.text = "Rozumím, pokračovat"
	ok.name = "ContinueButton"
	ok.pressed.connect(func(): _ack_warning(""))
	actions.add_child(ok)
	var mute := Button.new()
	mute.text = "Ztlumit citlivá témata"
	mute.pressed.connect(func(): _ack_warning("muted"))
	actions.add_child(mute)
	var cfg := Button.new()
	cfg.text = "Nastavení…"
	cfg.pressed.connect(func():
		_ack_warning("")
		_menu.visible = true
		_sync_from_settings())
	actions.add_child(cfg)
	for b in actions.get_children():
		b.custom_minimum_size.y = 42.0
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _ack_warning(mh_mode: String) -> void:
	if _settings != null:
		if mh_mode != "":
			_settings.set_value("mental_health", mh_mode, false)
			_settings.set_value("intrusive_thoughts", 1, false)
			# Ztlumit citlivá témata ztlumí i předsudky kvůli identitě (bez odmítnutí).
			_settings.set_value("prejudice", "muted", false)
		_settings.set_value("warning_ack", true)
	_warning.visible = false


func _build_menu() -> void:
	_menu = _panel(600)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_menu.add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 8)
	scroll.add_child(v)
	v.add_child(_label("Nastavení obsahu", 22, Color(1.0, 0.8, 0.45)))
	_intro = _label("V multiplayeru o tom, co se ve světě děje (ataky, alkohol), rozhoduje nastavení serveru. "
		+ "Zobrazení myšlenek, zkreslení a cenzuru si řídí každý hráč sám.", 12, Color(0.75, 0.75, 0.75))
	v.add_child(_intro)
	# (d) Server a hráči – živě podle NetSession (offline / hostuji / připojen).
	_server_box = VBoxContainer.new()
	_server_box.name = "ServerRulesBox"
	_server_box.add_theme_constant_override("separation", 4)
	var sbg := PanelContainer.new()
	var ssb := StyleBoxFlat.new()
	ssb.bg_color = Color(0.13, 0.13, 0.16, 0.9)
	ssb.set_corner_radius_all(6)
	ssb.set_content_margin_all(10)
	sbg.add_theme_stylebox_override("panel", ssb)
	sbg.add_child(_server_box)
	v.add_child(sbg)
	_server_title = _label("Server a hráči", 16, Color(0.85, 0.9, 1.0))
	_server_title.name = "ServerRulesTitle"
	_server_box.add_child(_server_title)
	_server_text = _label("", 13, Color(0.88, 0.88, 0.9))
	_server_text.name = "ServerRulesText"
	_server_box.add_child(_server_text)

	_mh = _option(v, "Duševní zdraví (úzkost, panické ataky…)", ["Plně", "Ztlumeně (bez atak, méně myšlenek)", "Vypnuto (jen běžný stres)"])
	_mh.item_selected.connect(func(i: int): _apply("mental_health", ["full", "muted", "off"][i]))
	_scope_note(v, "mental_health")
	_prejudice = _option(v, "Předsudky kvůli identitě (coming out – odmítnutí, vyzrazení)",
		["Plně (i odmítnutí a vyzrazení)", "Ztlumeně (bez odmítnutí, nejvýš „potřebuju čas“)", "Vypnuto (okolí přijímá)"])
	_prejudice.name = "Prejudice"
	_prejudice.tooltip_text = "Jak okolí reaguje, když postava řekne, kdo je (orientace, genderová identita). Plně: někdo může odmítnout nebo to říct dál bez svolení. Ztlumeně: nikdo neodmítne, nanejvýš potřebuje čas. Vypnuto: okolí přijímá, nic se nevyzrazuje a skrývání nezatěžuje. Mění jen reakce okolí – postavy všech identit a orientací ve hře zůstávají a coming out jde vždy."
	_prejudice.item_selected.connect(func(i: int): _apply("prejudice", PREJ_IDS[clampi(i, 0, 2)]))
	_scope_note(v, "prejudice")
	_thoughts = _option(v, "Rušivé myšlenky v UI", ["Vypnuto", "Jemně", "Normálně", "Silně"])
	_thoughts.item_selected.connect(func(i: int): _apply("intrusive_thoughts", i))
	_fx = _check(v, "Zkreslení obrazu a zvuku při úzkosti (vinětace, tlumení, tlukot srdce)")
	_fx.toggled.connect(func(on: bool): _apply("distortion_fx", on))
	var row := VBoxContainer.new()
	row.add_child(_label("Síla zkreslení", 13))
	_fx_strength = HSlider.new()
	_fx_strength.min_value = 0.0
	_fx_strength.max_value = 1.0
	_fx_strength.step = 0.05
	_fx_strength.custom_minimum_size = Vector2(120, 28)
	_fx_strength.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fx_strength.value_changed.connect(func(val: float): _apply("distortion_strength", val))
	row.add_child(_fx_strength)
	v.add_child(row)
	_film = _check(v, "Filmový obraz (jemné zrno a vinětace)")
	_film.name = "FilmLook"
	_film.tooltip_text = "Jemné filmové zrno, mírná aberace a vinětace nad scénou (ne přes text). Psychické stavy vlastní postavy obraz dál mění podle volby zkreslení výše."
	_film.toggled.connect(func(on: bool): _apply("film_look", on))
	_reduce_motion = _check(v, "Omezit pohyb kamery (bez chvění a houpání)")
	_reduce_motion.name = "ReduceMotion"
	_reduce_motion.tooltip_text = "Přístupnost: kamera se při úzkosti nechvěje, při opilosti nehoupe, nemění zorné pole, nevidí dvojitě a setrvačnost při skleslosti je nejvýš krátká. Barvy obrazu se mění dál."
	_reduce_motion.toggled.connect(func(on: bool): _apply("reduce_motion", on))
	_psyche_sound = _option(v, "Zvuk podle psychiky", ["Plně (i pískání v uších při panice)", "Jemně (poloviční, bez pískání a rozmazání)", "Vypnuto"])
	_psyche_sound.name = "PsycheSound"
	_psyche_sound.tooltip_text = "Jak zní svět zevnitř hlavy vlastní postavy: při skleslosti tlumeně a z dálky, při rostoucí úzkosti ostřeji a se zrychleným dechem, při panice zavřeně s tichým pískáním v uších, po alkoholu rozmazaně. Jemně = poloviční síla bez pískání a rozmazání. Vypnuto platí hned. Řídí se i volbou zkreslení a nastavením témat."
	_psyche_sound.item_selected.connect(func(i: int): _apply("psyche_sound", PSYCHE_SOUND_IDS[clampi(i, 0, 2)]))
	_audio_enabled = _check(v, "Herní zvuk zapnutý (hudba, ruchy, hlasy)")
	_audio_enabled.name = "AudioEnabled"
	_audio_enabled.toggled.connect(func(on: bool): _apply("audio_enabled", on))
	_addiction = _check(v, "Závislosti (alkohol, později hazard)")
	_addiction.toggled.connect(func(on: bool): _apply("addiction", on))
	_scope_note(v, "addiction")
	_voices = _option(v, "Hlasy postav", ["Beze slov", "Řeč z textu (syntetická)",
		"Přirozenější řeč – Piper (CPU)", "Vypnuto"])
	# Browser builds have no Python/ONNX engine. Hide an unusable choice by disabling it,
	# rather than silently returning to the old robotic formant synthesizer.
	_voices.set_item_disabled(2, not (NeuralVoice.supported("kasandra") and NeuralVoice.supported("jirka")))
	_voices.set_item_tooltip(2, "Vyžaduje lokální Python a české modely Piper; web zatím není podporován.")
	_voices.item_selected.connect(func(i: int): _apply("character_voices", VOICE_IDS[i]))
	_crowd = _option(v, "Detail postav v dálce (výkon)", ["Nízký (rychlejší)", "Střední", "Vysoký"])
	_crowd.name = "CrowdDetail"
	_crowd.tooltip_text = "Vzdálené postavy mají jednodušší vlasy a tvář. Vyšší detail = hezčí dav, nižší = plynulejší hra."
	_crowd.item_selected.connect(func(i: int): _apply("crowd_detail", i))
	_adaptive_music = _check(v, "Hudba podle tlaku doma (dluhy, hádky, skleslost)")
	_adaptive_music.name = "AdaptiveMusic"
	_adaptive_music.tooltip_text = "Když je doma zle, hraje skladba Tíha s vrstvami podle toho, co tlačí. Vypnuto = jen hudba podle denní doby."
	_adaptive_music.toggled.connect(func(on: bool): _apply("adaptive_music", on))
	_body_change = _check(v, "Tělo se mění podle života (pohyb, jídlo, pití, spánek)")
	_body_change.name = "BodyChange"
	_body_change.tooltip_text = "Pomalé změny postavy během týdnů: pohyb přidá svaly a kondici, dlouhé sezení, jídlo bez hladu, pití a nedostatek spánku spíš přidají. Hladovění postavu nezhubne a hra změny těla nijak neodměňuje. V multiplayeru rozhoduje server. Vypnuto = postavy vypadají jako z editoru."
	_body_change.toggled.connect(func(on: bool): _apply("body_change", on))
	# B5: ořez stěn kamerou (klávesa C ve hře).
	_walls = _option(v, "Stěny domu (C)", ["Ořez u postavy", "Snížené", "Plné"])
	_walls.name = "WallMode"
	_walls.tooltip_text = "Ořez: stěny mezi kamerou a vybranou postavou se sníží. Snížené: všechny stěny nízko. Plné: stěny v plné výšce. Mění jen pohled, ne hru."
	_walls.item_selected.connect(func(i: int): _apply("wall_mode", ["cut", "down", "full"][clampi(i, 0, 2)]))
	# (d) Multiplayer: jaké záměrné konflikty přijímám od postav jiných hráčů (NPC a hádky z rozhovoru se netýká).
	_pvp = _option(v, "Konflikty s jinými hráči (multiplayer)", ["Žádné", "Jen mírné (výčitky, mlčení, konfrontace)", "Plné (i urážky, manipulace, pomluvy, vyražení dveří)"])
	_pvp.name = "PvpPref"
	_pvp.tooltip_text = "Platí oběma směry: kdo se chrání, sám na jiné hráče neútočí. Rozchod, omluva, vyříkání si a odvolání souhlasu jdou vždy. Po vlastním útoku se ochrana zapne až za 90 s."
	_pvp.item_selected.connect(func(i: int): _apply("pvp_pref", PVP_IDS[clampi(i, 0, 2)]))
	_scope_note(v, "pvp_pref")
	_server_pvp = _option(v, "Když hostuji: nejvýš povolené konflikty mezi hráči", ["Žádné", "Jen mírné", "Plné"])
	_server_pvp.name = "ServerPvpMax"
	_server_pvp.tooltip_text = "Strop pro celý server. Hráči se připojením dozví pravidla serveru včetně tohoto stropu."
	_server_pvp.item_selected.connect(func(i: int): _apply("server_pvp_max", PVP_IDS[clampi(i, 0, 2)]))
	_scope_note(v, "server_pvp_max")
	# C6a: velikost textu a ovládacích prvků editoru postavy (sdílená hodnota s posuvníkem v editoru).
	var srow := VBoxContainer.new()
	_ui_scale_label = _label("Velikost textu v editoru postavy: 100 %", 13)
	_ui_scale_label.name = "UiScaleLabel"
	srow.add_child(_ui_scale_label)
	_ui_scale = HSlider.new()
	_ui_scale.name = "UiScale"
	_ui_scale.min_value = 0.8
	_ui_scale.max_value = 1.6
	_ui_scale.step = 0.1
	_ui_scale.value = 1.0
	_ui_scale.custom_minimum_size = Vector2(120, 28)
	_ui_scale.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ui_scale.value_changed.connect(func(val: float):
		_ui_scale_label.text = "Velikost textu v editoru postavy: %d %%" % roundi(val * 100.0)
		_apply("ui_scale", val))
	srow.add_child(_ui_scale)
	v.add_child(srow)
	_profanity = _check(v, "Sprostá mluva v dialozích (vypnuto = cenzura k***a)")
	_profanity.toggled.connect(func(on: bool): _apply("profanity", on))
	_sh_ed = _check(v, "Sebepoškozování a poruchy příjmu potravy (jen přes emoce a vztahy; zatím ve hře nejsou)")
	_sh_ed.toggled.connect(func(on: bool): _apply("sh_ed_topics", on))
	_scope_note(v, "sh_ed_topics")
	_adult_intimacy = _check(v, "Dobrovolná intimita dospělých (neexplicitní; výchozí vypnuto)")
	_adult_intimacy.toggled.connect(func(on: bool): _apply("adult_intimacy", on))
	_scope_note(v, "adult_intimacy")
	v.add_child(HSeparator.new())
	v.add_child(_crisis_box())
	v.add_child(HSeparator.new())
	var row2 := VBoxContainer.new()
	row2.add_theme_constant_override("separation", 5)
	v.add_child(row2)
	var warn := Button.new()
	warn.text = "Znovu zobrazit upozornění"
	warn.pressed.connect(func():
		_menu.visible = false
		_warning.visible = true)
	row2.add_child(warn)
	var reset := Button.new()
	reset.text = "Výchozí"
	reset.pressed.connect(func():
		if _settings != null:
			var ack: bool = bool(_settings.get_value("warning_ack"))
			_settings.reset()
			_settings.set_value("warning_ack", ack)
		_sync_from_settings())
	row2.add_child(reset)
	# C8: návrat do hlavního menu jen ze hry (scéna s return_to_menu), ne z menu samotného.
	var scene := get_tree().current_scene if is_inside_tree() else null
	if scene != null and scene.has_method("return_to_menu"):
		var back := Button.new()
		back.name = "ReturnToMenu"
		back.text = "Hlavní menu (uloží hru)"
		back.pressed.connect(func():
			_menu.visible = false
			var sc := get_tree().current_scene
			if sc != null and sc.has_method("return_to_menu"):
				sc.return_to_menu())
		row2.add_child(back)
	var close := Button.new()
	close.text = "Zavřít (Esc)"
	close.pressed.connect(func(): _menu.visible = false)
	row2.add_child(close)


func _option(parent: Control, title: String, items: Array) -> OptionButton:
	parent.add_child(_label(title, 14))
	var o := OptionButton.new()
	for it in items:
		o.add_item(String(it))
	o.clip_text = true
	o.fit_to_longest_item = false
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(o)
	return o


func _check(parent: Control, title: String) -> CheckBox:
	var c := CheckBox.new()
	c.text = title
	c.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(c)
	return c


func _apply(key: String, v: Variant) -> void:
	if _syncing or _settings == null:
		return
	# Strop serveru na klientu nic neřídí (určuje hostitel) – volba je zamčená, tohle je pojistka.
	if key == "server_pvp_max" and _net_mode() == "client":
		return
	_settings.set_value(key, v)
	# Server může změnu volby odmítnout (limiter) bez nového stavu: hned „čekám na potvrzení“, a po
	# uplynutí okna potvrzení se panel obnoví sám, aby poctivě ukázal, že volba neplatí.
	if key == "pvp_pref" and is_inside_tree() and _net_mode() == "client":
		refresh_server_section.call_deferred()
		get_tree().create_timer(Rules.PREF_CONFIRM_SECONDS + 0.2).timeout.connect(refresh_server_section)


# ---------------------------------------------------------------- (d) server a hráči

## Hra předá svou NetSession (jinak ji panel najde u rodiče – main.gd má vlastnost `net`).
func bind_net(n: Node) -> void:
	if _net == n:
		return
	_disconnect_net()
	_net = n
	if _net != null and is_instance_valid(_net):
		for sig in ["server_rules_changed", "pvp_state_changed", "roster_changed"]:
			if _net.has_signal(sig) and not _net.is_connected(sig, _on_net_changed):
				_net.connect(sig, _on_net_changed)
	refresh_server_section()


func _disconnect_net() -> void:
	if _net == null or not is_instance_valid(_net):
		_net = null
		return
	for sig in ["server_rules_changed", "pvp_state_changed", "roster_changed"]:
		if _net.has_signal(sig) and _net.is_connected(sig, _on_net_changed):
			_net.disconnect(sig, _on_net_changed)
	_net = null


func _find_net() -> Node:
	if _net != null and is_instance_valid(_net):
		return _net
	_net = null
	var par := get_parent()
	if par != null:
		var n: Variant = par.get("net")
		if n is Node and is_instance_valid(n):
			bind_net(n)
	return _net


func _on_net_changed(_x: Variant = null) -> void:
	if _menu != null and _menu.visible:
		refresh_server_section()


func _net_mode() -> String:
	var n := _find_net()
	if n == null or not n.has_method("rules_view"):
		return "offline"
	return String(n.rules_view().get("mode", "offline"))


## Pohled sítě pro panel ({} → offline).
func server_view() -> Dictionary:
	var n := _find_net()
	if n == null or not n.has_method("rules_view"):
		return {"mode": "offline", "players": 0, "rules": {}, "pvp": {}}
	return n.rules_view()


## Text sekce (pro testy i UI).
func server_section_text() -> String:
	return _server_text.text if _server_text != null else ""


func refresh_server_section() -> void:
	if _server_text == null:
		return
	var view := server_view()
	var nm := String(view.get("mode", "offline"))
	var pl: Dictionary = Rules.panel_lines(view, _settings)
	_server_title.text = String(pl["title"])
	_server_text.text = "\n".join(pl["lines"])
	for key in _scope_notes:
		var l: Label = _scope_notes[key]
		var note := Rules.scope_note(String(key), nm)
		l.text = note
		l.visible = note != ""
	if _server_pvp != null:
		_server_pvp.disabled = nm == "client"
		_server_pvp.tooltip_text = "Strop určuje hostitel tohoto serveru." if nm == "client" \
			else "Strop pro celý server. Hráči se připojením dozví pravidla serveru včetně tohoto stropu."
	if _intro != null:
		match nm:
			"client":
				_intro.text = "Jsi na cizím serveru: o tom, co se ve světě děje (ataky, alkohol, intimita), rozhoduje hostitel. Tady si řídíš, co uvidíš ty."
			"host", "dedicated":
				_intro.text = "Hostuješ: nastavení obsahu níže platí pro celý svět a všechny hráče. Zobrazení myšlenek, zkreslení a cenzuru si řídí každý hráč sám."
			_:
				_intro.text = "V multiplayeru o tom, co se ve světě děje (ataky, alkohol), rozhoduje nastavení serveru. Zobrazení myšlenek, zkreslení a cenzuru si řídí každý hráč sám."


func _scope_note(parent: Control, key: String) -> void:
	var l := _label("", 12, Color(0.62, 0.72, 0.85))
	l.name = "Scope_" + key
	l.visible = false
	parent.add_child(l)
	_scope_notes[key] = l


func _process(delta: float) -> void:
	# Odpočet odkladu ochrany běží jen s otevřeným panelem a jen když něco čeká.
	if _menu == null or not _menu.visible:
		return
	_tick += delta
	if _tick < 1.0:
		return
	_tick = 0.0
	var st: Dictionary = server_view().get("pvp", {})
	if not st.is_empty() and String(st.get("pending", "")) != "":
		refresh_server_section()


func _sync_from_settings() -> void:
	if _settings == null:
		return
	_syncing = true
	_mh.select(maxi(["full", "muted", "off"].find(String(_settings.get_value("mental_health"))), 0))
	if _prejudice != null:
		_prejudice.select(maxi(PREJ_IDS.find(String(_settings.get_value("prejudice"))), 0))
	_thoughts.select(clampi(int(_settings.get_value("intrusive_thoughts")), 0, 3))
	_fx.button_pressed = bool(_settings.get_value("distortion_fx"))
	_fx_strength.value = float(_settings.get_value("distortion_strength"))
	if _film != null:
		_film.button_pressed = bool(_settings.get_value("film_look"))
	if _reduce_motion != null:
		_reduce_motion.button_pressed = bool(_settings.get_value("reduce_motion"))
	if _psyche_sound != null:
		_psyche_sound.select(maxi(PSYCHE_SOUND_IDS.find(String(_settings.get_value("psyche_sound"))), 0))
	_addiction.button_pressed = bool(_settings.get_value("addiction"))
	_audio_enabled.button_pressed = bool(_settings.get_value("audio_enabled"))
	_profanity.button_pressed = bool(_settings.get_value("profanity"))
	if _adaptive_music != null:
		_adaptive_music.button_pressed = bool(_settings.get_value("adaptive_music"))
	if _body_change != null:
		_body_change.button_pressed = bool(_settings.get_value("body_change"))
	if _ui_scale != null:
		_ui_scale.value = float(_settings.get_value("ui_scale"))
		_ui_scale_label.text = "Velikost textu v editoru postavy: %d %%" % roundi(_ui_scale.value * 100.0)
	if _crowd != null:
		_crowd.select(clampi(int(_settings.get_value("crowd_detail")), 0, 2))
	if _walls != null:
		_walls.select(maxi(["cut", "down", "full"].find(String(_settings.get_value("wall_mode"))), 0))
	if _voices != null:
		_voices.select(maxi(VOICE_IDS.find(String(_settings.get_value("character_voices"))), 0))
	if _pvp != null:
		_pvp.select(maxi(PVP_IDS.find(String(_settings.get_value("pvp_pref"))), 0))
	if _server_pvp != null:
		_server_pvp.select(maxi(PVP_IDS.find(String(_settings.get_value("server_pvp_max"))), 0))
	_sh_ed.button_pressed = bool(_settings.get_value("sh_ed_topics"))
	_adult_intimacy.button_pressed = bool(_settings.get_value("adult_intimacy"))
	_syncing = false
	refresh_server_section()


func _unhandled_input(event: InputEvent) -> void:
	# Když je menu otevřené, klávesy nejdou do hry (kromě Esc, který menu zavře).
	if is_open() and event is InputEventKey and event.pressed and event.keycode != KEY_ESCAPE:
		get_viewport().set_input_as_handled()