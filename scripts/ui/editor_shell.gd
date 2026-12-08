extends VBoxContainer
## EditorShell (C6a) – sdílená kostra editoru postavy pro TVORBU i ÚPRAVU.
##
## Co dělá:
##  - Záložky Tělo / Obličej / Kůže / Vlasy / Oblečení / Identita / Povaha / Příběh. Každá záložka je jedna
##    stránka v jednom ScrollContaineru; viditelná je vždy jen aktuální (skryté prvky Godot přeskakuje při
##    pohybu fokusu, takže Tab nikdy „nespadne“ do jiné záložky).
##  - Náhled postavy: na širokém okně vlevo vedle záložek, na úzkém (< WIDE_MIN_WIDTH) nahoře uvnitř posuvné
##    stránky, aby záložkám zbylo místo.
##  - ZÁKLAD / POKROČILÉ: prvky přidané s advanced = true se v základním režimu skryjí. Mění se jen zobrazení,
##    nikdy data postavy.
##  - Ovládání bez myši: Ctrl+Tab / Ctrl+Shift+Tab, Ctrl+PgDn / Ctrl+PgUp a na gamepadu L1 / R1 přepínají
##    záložky; po přepnutí dostane fokus první prvek záložky. Posuvníky se z klávesnice a gamepadu posouvají
##    po krocích KEY_STEP_FRACTION rozsahu (shell zachytí šipky/D-pad; Shift + šipka = jemný krok).
##    Zkratky platí jen když editor nic nepřekrývá (blocking_overlay – např. dílna oblečení).
##  - Škálování UI 0,8–1,6 (GameSettings „ui_scale“): písmo i minimální výška ovládacích prvků.
##  - Úzké okno (320 px): lišta záložek se zalamuje, mřížky přejdou na jeden sloupec, popisky a dlouhá
##    tlačítka se zalamují, rozbalovací nabídky ořezávají text – nic nepřeteče vodorovně.
##
## Shell nezná CharacterData ani pravidla; jen rozmisťuje ovládací prvky, které mu panely předají.

signal tab_changed(tab: String)
signal advanced_changed(on: bool)
signal ui_scale_changed(value: float)

const TABS := ["body", "face", "skin", "hair", "clothing", "identity", "personality", "story"]
const TAB_LABELS := {
	"body": "Tělo", "face": "Obličej", "skin": "Kůže", "hair": "Vlasy",
	"clothing": "Oblečení", "identity": "Identita", "personality": "Povaha", "story": "Příběh"}
const TAB_HINTS := {
	"body": "Věk, výška, stavba a proporce těla. Tvar těla nezávisí na pohlaví ani identitě.",
	"face": "Tvar hlavy, rysy obličeje, asymetrie a oči.",
	"skin": "Odstín a podtón pleti, pihy, znaménka, stárnutí a líčení.",
	"hair": "Účes, barva vlasů, šediny, vlasová linie, obočí a vousy.",
	"clothing": "Oblečení pro běžný den, práci, společnost, spaní a sport.",
	"identity": "Jméno, rod, identita a hlas. Soukromé údaje vidí jen vlastník.",
	"personality": "Výrazné rysy, aspirace a jemné ladění povahy.",
	"story": "Rodina, dětství, minulé práce a vlastní příběh. Vše je soukromé."}

const SCALE_MIN := 0.8
const SCALE_MAX := 1.6
const SCALE_STEP := 0.1
const BASE_FONT := 16
const MIN_TARGET := 28.0          ## minimální výška klikacího/ovladatelného prvku při měřítku 1,0
const MIN_TARGET_ABS := 24.0      ## absolutní spodní mez i při měřítku 0,8 (WCAG 2.2 „Target Size (Minimum)“ 24 px; audit Gemini 29. 11.)
const WIDE_MIN_WIDTH := 900.0
const KEY_STEP_FRACTION := 0.05
const PREVIEW_WIDE_RATIO := 0.85  ## poměr šířky náhledu vůči stránce v širokém rozložení

## Testy / hostitelé mohou vnutit vlastní nastavení (Node se set_value/get_value/changed).
var settings_override: Node = null
## Když je platné a viditelné, zkratky záložek se ignorují (překryvné okno má vlastní ovládání).
var blocking_overlay: Control = null

var _split: BoxContainer
var _preview_slot: VBoxContainer
var _right: VBoxContainer
var _tab_bar: HFlowContainer
var _tab_buttons := {}
var _group := ButtonGroup.new()
var _mode_row: HFlowContainer
var _advanced_toggle: CheckButton
var _scale_slider: HSlider
var _scale_label: Label
var _page_title: Label
var _page_hint: Label
var _scroll: ScrollContainer
var _content: VBoxContainer
var _pages := {}
var _basic_notes := {}
var _advanced_controls: Array = []
var _scale_roots: Array = []
var _current := ""
var _advanced := false
var _scale := 1.0
var _wide := true
var _theme := Theme.new()
var _dirty := false
var _syncing := false
var _settings_node: Node = null


func _init() -> void:
	name = "EditorShell"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	theme = _theme
	_theme.default_font_size = BASE_FONT
	add_theme_constant_override("separation", 6)

	_tab_bar = HFlowContainer.new()
	_tab_bar.name = "TabBar"
	_tab_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_tab_bar)
	for tab in TABS:
		var b := Button.new()
		b.name = "Tab_" + tab
		b.text = TAB_LABELS[tab]
		b.toggle_mode = true
		b.button_group = _group
		b.focus_mode = Control.FOCUS_ALL
		b.tooltip_text = "%s (Ctrl+Tab / Ctrl+PgDn další, Ctrl+Shift+Tab / Ctrl+PgUp předchozí, gamepad L1/R1)" % TAB_LABELS[tab]
		b.pressed.connect(_on_tab_pressed.bind(tab))
		# Čtečky obrazovky (AccessKit): co v záložce je (Grok #604).
		if "accessibility_description" in b:
			b.set("accessibility_description", TAB_HINTS[tab])
		_tab_bar.add_child(b)
		_tab_buttons[tab] = b

	_mode_row = HFlowContainer.new()
	_mode_row.name = "ModeRow"
	_mode_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_mode_row)
	_advanced_toggle = CheckButton.new()
	_advanced_toggle.name = "AdvancedToggle"
	_advanced_toggle.text = "Pokročilé volby"
	_advanced_toggle.focus_mode = Control.FOCUS_ALL
	_advanced_toggle.tooltip_text = "Základ ukazuje hlavní volby. Pokročilé přidají jemné ladění. Data postavy se nemění."
	_advanced_toggle.toggled.connect(_on_advanced_toggled)
	_mode_row.add_child(_advanced_toggle)
	# HFlow: na úzkém okně při velkém měřítku se popisek a posuvník zalomí pod sebe.
	var scale_box := HFlowContainer.new()
	scale_box.name = "ScaleBox"
	_mode_row.add_child(scale_box)
	var scale_caption := Label.new()
	scale_caption.text = "Velikost textu"
	scale_box.add_child(scale_caption)
	_scale_slider = HSlider.new()
	_scale_slider.name = "UiScale"
	_scale_slider.min_value = SCALE_MIN
	_scale_slider.max_value = SCALE_MAX
	_scale_slider.step = SCALE_STEP
	_scale_slider.value = 1.0
	_scale_slider.custom_minimum_size = Vector2(110, 0)
	_scale_slider.focus_mode = Control.FOCUS_ALL
	_scale_slider.value_changed.connect(_on_scale_slider)
	scale_box.add_child(_scale_slider)
	_scale_label = Label.new()
	_scale_label.name = "UiScaleLabel"
	_scale_label.custom_minimum_size = Vector2(48, 0)
	_scale_label.text = "100 %"
	scale_box.add_child(_scale_label)

	_split = BoxContainer.new()
	_split.name = "Split"
	_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_split.add_theme_constant_override("separation", 10)
	add_child(_split)
	_preview_slot = VBoxContainer.new()
	_preview_slot.name = "PreviewSlot"
	_preview_slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_slot.size_flags_stretch_ratio = PREVIEW_WIDE_RATIO
	_split.add_child(_preview_slot)
	_right = VBoxContainer.new()
	_right.name = "Pages"
	_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_split.add_child(_right)
	_page_title = Label.new()
	_page_title.name = "PageTitle"
	_page_title.add_theme_font_size_override("font_size", 19)
	_page_title.add_theme_color_override("font_color", Color(0.86, 0.80, 0.70))
	_right.add_child(_page_title)
	_page_hint = Label.new()
	_page_hint.name = "PageHint"
	_page_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_page_hint.add_theme_color_override("font_color", Color(0.70, 0.69, 0.66))
	_right.add_child(_page_hint)
	_scroll = ScrollContainer.new()
	_scroll.name = "PageScroll"
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_right.add_child(_scroll)
	_content = VBoxContainer.new()
	_content.name = "PageContent"
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(_content)
	for tab in TABS:
		var page := VBoxContainer.new()
		page.name = "Page_" + tab
		page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		page.add_theme_constant_override("separation", 8)
		page.visible = false
		_content.add_child(page)
		_pages[tab] = page
		var note := Label.new()
		note.name = "BasicNote_" + tab
		note.text = "Další jemné volby najdeš po zapnutí „Pokročilé volby“."
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note.add_theme_color_override("font_color", Color(0.70, 0.69, 0.66))
		note.visible = false
		page.add_child(note)
		_basic_notes[tab] = note
	set_tab(TABS[0], false)


func _ready() -> void:
	var gs := _settings()
	if gs != null:
		_settings_node = gs
		if gs.has_signal("changed") and not gs.changed.is_connected(_on_setting_changed):
			gs.changed.connect(_on_setting_changed)
		_syncing = true
		set_ui_scale(_read_setting("ui_scale", 1.0), false)
		set_advanced(bool(_read_setting("editor_advanced", false)), false)
		_syncing = false
	if not get_viewport().size_changed.is_connected(_on_viewport_resized):
		get_viewport().size_changed.connect(_on_viewport_resized)
	if not get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.connect(_on_node_added)
	_on_viewport_resized()
	# Prvky přidané před vstupem do stromu označily shell jako „dirty“ bez naplánovaného flush – teď ho naplánovat.
	_dirty = false
	_mark_dirty()


func _exit_tree() -> void:
	if is_instance_valid(_settings_node) and _settings_node.has_signal("changed") and _settings_node.changed.is_connected(_on_setting_changed):
		_settings_node.changed.disconnect(_on_setting_changed)
	if get_tree() != null and get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)
	var vp := get_viewport()
	if vp != null and vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.disconnect(_on_viewport_resized)


# ------------------------------------------------------------------ veřejné API

## Přidá ovládací prvek na stránku záložky. advanced = prvek je jen v režimu Pokročilé.
func add_to_tab(tab: String, control: Control, advanced := false) -> Control:
	if not _pages.has(tab) or control == null:
		return null
	var page: VBoxContainer = _pages[tab]
	if control.get_parent() != null:
		control.get_parent().remove_child(control)
	page.add_child(control)
	# Poznámka „další volby v Pokročilých“ zůstává vždy poslední.
	page.move_child(_basic_notes[tab], page.get_child_count() - 1)
	if control.size_flags_horizontal == Control.SIZE_FILL:
		control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if advanced:
		_advanced_controls.append(control)
		control.visible = _advanced
	_update_basic_notes()
	_mark_dirty()
	return control


## Kontejner, do kterého panel vloží náhled postavy.
func preview_slot() -> VBoxContainer:
	return _preview_slot


## Stránka záložky (pro testy a pro hostitele, kteří potřebují vložit prvek na konkrétní místo).
func page(tab: String) -> VBoxContainer:
	return _pages.get(tab)


func tab_button(tab: String) -> Button:
	return _tab_buttons.get(tab)


func current_tab() -> String:
	return _current


func tab_of(control: Node) -> String:
	for tab in _pages:
		if (_pages[tab] as Node).is_ancestor_of(control):
			return tab
	return ""


func is_advanced() -> bool:
	return _advanced


func ui_scale() -> float:
	return _scale


func is_wide() -> bool:
	return _wide


## Další prvky mimo shell (nadpis panelu, tlačítka akcí), které se mají škálovat spolu s editorem.
func register_scale_root(control: Control) -> void:
	if control != null and not _scale_roots.has(control):
		_scale_roots.append(control)
		_mark_dirty()


func set_tab(tab: String, focus := true) -> bool:
	if not _pages.has(tab):
		return false
	var changed := tab != _current
	_current = tab
	for t in _pages:
		(_pages[t] as Control).visible = t == tab
	for t2 in _tab_buttons:
		(_tab_buttons[t2] as Button).set_pressed_no_signal(t2 == tab)
	_page_title.text = TAB_LABELS[tab]
	_page_hint.text = TAB_HINTS[tab]
	_scroll.scroll_vertical = 0
	if focus:
		focus_first()
	if changed:
		tab_changed.emit(tab)
	return changed


## Přepne o dir záložek (±1) s přetečením přes okraj.
func cycle_tab(dir: int) -> String:
	var i := TABS.find(_current)
	var n := TABS.size()
	var next: String = TABS[((i + dir) % n + n) % n]
	set_tab(next, true)
	return next


## Fokus na první ovladatelný viditelný prvek aktuální záložky. Vrací ho (nebo null).
func focus_first() -> Control:
	var c := first_focusable(_pages[_current])
	if c != null and c.is_inside_tree():
		c.grab_focus()
		_scroll.ensure_control_visible(c)
	elif _tab_buttons[_current].is_inside_tree():
		(_tab_buttons[_current] as Button).grab_focus()
		return _tab_buttons[_current]
	return c


## Všechny ovladatelné prvky stránky v pořadí stromu (jen viditelné, ne zakázané).
func focusables(tab: String) -> Array:
	var out: Array = []
	if _pages.has(tab):
		_collect_focusables(_pages[tab], out)
	return out


func set_advanced(on: bool, save := true) -> void:
	_advanced = on
	if _advanced_toggle.button_pressed != on:
		_advanced_toggle.set_pressed_no_signal(on)
	var alive: Array = []
	for c in _advanced_controls:
		if is_instance_valid(c):
			(c as Control).visible = on
			alive.append(c)
	_advanced_controls = alive
	_update_basic_notes()
	# Fokus nesmí zůstat na právě skrytém prvku.
	var vp := get_viewport() if is_inside_tree() else null
	if vp != null:
		var f := vp.gui_get_focus_owner()
		if f != null and is_ancestor_of(f) and not f.is_visible_in_tree():
			focus_first()
	if save and not _syncing:
		_write_setting("editor_advanced", on)
	advanced_changed.emit(on)


## Měřítko písma a ovládacích prvků 0,8–1,6 po 0,1.
func set_ui_scale(value: float, save := true) -> float:
	if not is_finite(value):
		value = 1.0
	var s := clampf(snappedf(value, SCALE_STEP), SCALE_MIN, SCALE_MAX)
	_scale = s
	_theme.default_font_size = roundi(BASE_FONT * s)
	if not is_equal_approx(_scale_slider.value, s):
		_scale_slider.set_value_no_signal(s)
	_scale_label.text = "%d %%" % roundi(s * 100.0)
	_rescale_now()
	if save and not _syncing:
		_write_setting("ui_scale", s)
	ui_scale_changed.emit(s)
	return s


## Rozložení podle šířky (široké = náhled vedle stránek; úzké = náhled nahoře ve stránce).
func layout_for_width(width: float) -> void:
	var wide := width >= WIDE_MIN_WIDTH
	_wide = wide
	_split.vertical = not wide
	if wide:
		if _preview_slot.get_parent() != _split:
			_preview_slot.get_parent().remove_child(_preview_slot)
			_split.add_child(_preview_slot)
			_split.move_child(_preview_slot, 0)
		_right.visible = true
	else:
		if _preview_slot.get_parent() != _content:
			_preview_slot.get_parent().remove_child(_preview_slot)
			_content.add_child(_preview_slot)
			_content.move_child(_preview_slot, 0)
	_apply_narrow(_content, not wide)
	_apply_narrow(_preview_slot, not wide)
	for r in _scale_roots:
		if is_instance_valid(r):
			# Mřížky mimo shell (např. lišta akcí panelu) si řídí panel sám – jen zalamování textu.
			_apply_narrow(r, not wide, false)


# ------------------------------------------------------------------ vstup

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not _shortcuts_allowed():
		return
	var dir := 0
	var key := event as InputEventKey
	if key != null and key.pressed and key.ctrl_pressed and not key.alt_pressed:
		if key.keycode == KEY_TAB:
			dir = -1 if key.shift_pressed else 1
		elif key.keycode == KEY_PAGEDOWN:
			dir = 1
		elif key.keycode == KEY_PAGEUP:
			dir = -1
	var joy := event as InputEventJoypadButton
	if joy != null and joy.pressed:
		if joy.button_index == JOY_BUTTON_RIGHT_SHOULDER:
			dir = 1
		elif joy.button_index == JOY_BUTTON_LEFT_SHOULDER:
			dir = -1
	if dir != 0:
		cycle_tab(dir)
		get_viewport().set_input_as_handled()
		return
	# Posuvník s fokusem: šipka / D-pad / páčka = krok KEY_STEP_FRACTION rozsahu (Godot 4 nemá custom_step).
	# Shift + šipka ponechá jemný krok posuvníku (přesné doladění z klávesnice).
	var f := get_viewport().gui_get_focus_owner()
	if f is HSlider and f != _scale_slider and is_ancestor_of(f) and (f as Slider).editable:
		if key != null and key.shift_pressed:
			return
		var d := 0
		if event.is_action_pressed("ui_right", true):
			d = 1
		elif event.is_action_pressed("ui_left", true):
			d = -1
		if d != 0:
			var sl := f as Slider
			sl.value = clampf(sl.value + d * key_step(sl), sl.min_value, sl.max_value)
			get_viewport().set_input_as_handled()


## Krok posuvníku z klávesnice/gamepadu (5 % rozsahu, aspoň jemný krok posuvníku).
static func key_step(sl: Range) -> float:
	if sl == null or sl.max_value <= sl.min_value:
		return 0.0
	return maxf((sl.max_value - sl.min_value) * KEY_STEP_FRACTION, sl.step)


func _shortcuts_allowed() -> bool:
	if is_instance_valid(blocking_overlay) and blocking_overlay.is_visible_in_tree():
		return false
	return true


# ------------------------------------------------------------------ vnitřní

func _on_tab_pressed(tab: String) -> void:
	set_tab(tab, false)


func _on_advanced_toggled(on: bool) -> void:
	set_advanced(on)


func _on_scale_slider(value: float) -> void:
	set_ui_scale(value)


func _on_viewport_resized() -> void:
	if is_inside_tree():
		layout_for_width(get_viewport_rect().size.x)


func _on_node_added(node: Node) -> void:
	if node is Control and is_ancestor_of(node):
		_mark_dirty()


func _mark_dirty() -> void:
	if _dirty:
		return
	_dirty = true
	if is_inside_tree():
		call_deferred("_flush")


func _flush() -> void:
	_dirty = false
	_rescale_now()
	if is_inside_tree():
		layout_for_width(get_viewport_rect().size.x)


func _rescale_now() -> void:
	_scale_tree(self, false)
	for r in _scale_roots:
		if is_instance_valid(r):
			_scale_tree(r, true)


## Uloží původní velikost písma a minimální výšku do meta a nastaví hodnotu pro aktuální měřítko.
## outside = prvek leží mimo shell (téma shellu na něj nepůsobí) → výchozí písmo se škáluje přepisem.
func _scale_tree(node: Node, outside: bool) -> void:
	if node is Control:
		var c := node as Control
		if not c.has_meta("_es_font"):
			c.set_meta("_es_font", int(c.get("theme_override_font_sizes/font_size")) if c.has_theme_font_size_override("font_size") else 0)
		var base_font: int = int(c.get_meta("_es_font"))
		if base_font > 0:
			c.add_theme_font_size_override("font_size", roundi(base_font * _scale))
		elif outside and (c is Label or c is BaseButton or c is LineEdit or c is TextEdit):
			c.add_theme_font_size_override("font_size", roundi(BASE_FONT * _scale))
		if (c is BaseButton or c is Range or c is LineEdit) and not (c is ScrollBar):
			if not c.has_meta("_es_min_y"):
				c.set_meta("_es_min_y", c.custom_minimum_size.y)
			var base_y: float = float(c.get_meta("_es_min_y"))
			c.custom_minimum_size.y = maxf(roundf(maxf(base_y, MIN_TARGET) * _scale), MIN_TARGET_ABS)
		if c is Slider and (c as Slider).focus_mode == Control.FOCUS_NONE:
			(c as Slider).focus_mode = Control.FOCUS_ALL
	for child in node.get_children():
		_scale_tree(child, outside)


## Úzké okno: mřížky na jeden sloupec, zalamování popisků a tlačítek, ořez rozbalovacích nabídek.
## Vše se dá vrátit (původní hodnoty v meta).
func _apply_narrow(node: Node, narrow: bool, grids := true) -> void:
	if node is GridContainer and grids:
		var g := node as GridContainer
		if not g.has_meta("_es_cols"):
			g.set_meta("_es_cols", g.columns)
		g.columns = 1 if narrow else int(g.get_meta("_es_cols"))
	elif node is OptionButton:
		var ob := node as OptionButton
		if not ob.has_meta("_es_fit"):
			ob.set_meta("_es_fit", ob.fit_to_longest_item)
			ob.set_meta("_es_clip", ob.clip_text)
		ob.fit_to_longest_item = false if narrow else bool(ob.get_meta("_es_fit"))
		ob.clip_text = true if narrow else bool(ob.get_meta("_es_clip"))
	elif node is Button:
		var b := node as Button
		var horizontal_parent := b.get_parent() is HBoxContainer or b.get_parent() is HFlowContainer
		if not horizontal_parent and "autowrap_mode" in b:
			if not b.has_meta("_es_wrap"):
				b.set_meta("_es_wrap", int(b.get("autowrap_mode")))
			b.set("autowrap_mode", TextServer.AUTOWRAP_WORD_SMART if narrow else int(b.get_meta("_es_wrap")))
	elif node is Label:
		var l := node as Label
		var p := l.get_parent()
		if not (p is HBoxContainer or p is HFlowContainer):
			if not l.has_meta("_es_wrap"):
				l.set_meta("_es_wrap", int(l.autowrap_mode))
			if narrow and l.autowrap_mode == TextServer.AUTOWRAP_OFF:
				l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			elif not narrow:
				l.set("autowrap_mode", int(l.get_meta("_es_wrap")))
	for child in node.get_children():
		_apply_narrow(child, narrow, grids)


func _update_basic_notes() -> void:
	for tab in _pages:
		var has_adv := false
		for c in _advanced_controls:
			if is_instance_valid(c) and (_pages[tab] as Node).is_ancestor_of(c):
				has_adv = true
				break
		(_basic_notes[tab] as Label).visible = has_adv and not _advanced


static func first_focusable(root: Node) -> Control:
	var out: Array = []
	_collect_focusables(root, out, 1)
	return out[0] if not out.is_empty() else null


static func _collect_focusables(node: Node, out: Array, limit := 100000) -> void:
	if out.size() >= limit:
		return
	if node is Control:
		var c := node as Control
		if not c.visible:
			return
		if c.focus_mode == Control.FOCUS_ALL and not (c is BaseButton and (c as BaseButton).disabled) \
				and not (c is ScrollBar) and c.is_visible_in_tree():
			out.append(c)
			if out.size() >= limit:
				return
	for child in node.get_children():
		_collect_focusables(child, out, limit)


func _settings() -> Node:
	if settings_override != null:
		return settings_override
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null("/root/GameSettings")
	return null


func _read_setting(key: String, def: Variant) -> Variant:
	var gs := _settings()
	if gs != null and gs.has_method("get_value"):
		var v: Variant = gs.get_value(key)
		if v != null:
			return v
	return def


func _write_setting(key: String, value: Variant) -> void:
	var gs := _settings()
	if gs != null and gs.has_method("set_value"):
		gs.set_value(key, value)


func _on_setting_changed(key: String) -> void:
	if _syncing:
		return
	_syncing = true
	if key == "ui_scale":
		set_ui_scale(float(_read_setting("ui_scale", 1.0)), false)
	elif key == "editor_advanced":
		set_advanced(bool(_read_setting("editor_advanced", false)), false)
	_syncing = false
