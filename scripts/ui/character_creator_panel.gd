extends Control
## Offline new-character transaction: editing/Cancel never touches the live
## household. Only Main validates and creates the actual authoritative agent.
const CharacterData := preload("res://scripts/character/character_data.gd")
const Validator := preload("res://scripts/character/character_validator.gd")
const Schema := preload("res://scripts/character/character_schema.gd")
const ClothingStudio := preload("res://scripts/ui/clothing_studio.gd")
const GarmentDesign := preload("res://scripts/clothing/garment_design.gd")
const Session := preload("res://scripts/character/character_edit_session.gd")
const Wardrobe := preload("res://scripts/assets/subculture_wardrobe.gd")
const Preview := preload("res://scripts/ui/character_preview.gd")
const SliderEditor := preload("res://scripts/ui/personality_slider_editor.gd")
const AppearanceEditor := preload("res://scripts/ui/appearance_slider_editor.gd")
const VoiceEditor := preload("res://scripts/ui/voice_editor.gd")
const StoryEditor := preload("res://scripts/ui/story_editor.gd")
const EditorShell := preload("res://scripts/ui/editor_shell.gd")
const Toolbox := preload("res://scripts/ui/character_toolbox.gd")
const NameField := preload("res://scripts/ui/name_field.gd")

## C8: panel skončil (true = postava potvrzena, false = zrušeno).
signal closed(created: bool)
## C8: režim hlavního menu – platný Callable(draft) -> {"ok", "reason", "errors"} nahradí
## Main.create_offline_character (menu postavu nespawnuje, jen ji předá hře jako ověřený kód).
var submit_handler: Callable = Callable()
var title_text := ""
var info_text := ""
var create_text := ""
## C8b: počáteční koncept (úprava poslední vlastní postavy z menu). Prázdný = nová výchozí postava.
## Panel ho ještě jednou opraví validátorem s aktuálním nastavením obsahu – nikdy mu slepě nevěří.
var initial_data: Dictionary = {}
## C8b: potvrzení počká, až náhled dostaví účes a oblečení (asynchronní stavba) – hráč potvrzuje to, co
## viděl, a scéna se nepřepíná uprostřed stavby. Nejvýš preview_wait_max_ms, pak se potvrdí i tak.
var wait_for_preview := false
var preview_wait_max_ms := 8000
## Testy: náhrada dotazu „staví se náhled?“ (Callable() -> bool).
var preview_busy_override: Callable = Callable()
## Diagnostika: jak dlouho poslední potvrzení čekalo na náhled (ms, -1 = nečekalo) a zda vypršel limit.
var last_submit_wait_ms := -1
var last_submit_timed_out := false

var _clothing_studio: Control
var main: Node
var _session := Session.new()
var _first: LineEdit
var _last: LineEdit
## C7c: přezdívka + obálky polí jmen se zpětnou vazbou filtru.
var _nick: LineEdit
var _first_field: VBoxContainer
var _last_field: VBoxContainer
var _nick_field: VBoxContainer
var _age: SpinBox
var _height: SpinBox
var _grammar: OptionButton
var _gender: OptionButton
var _hair: OptionButton
var _story: VBoxContainer
var _style: OptionButton
var _visual_preview: VBoxContainer
var _sliders: VBoxContainer
var _appearance: VBoxContainer
var _voice: VBoxContainer
var _status: Label
var _undo: Button
var _redo: Button
var _create: Button
var _shell: VBoxContainer
var _actions: GridContainer
var _toolbox: VBoxContainer
var _submit_wait_started := -1

func _ready() -> void:
    name = "CharacterCreatorPanel"
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    mouse_filter = Control.MOUSE_FILTER_STOP
    set_process(false)
    var shade := ColorRect.new()
    shade.color = Color(0.04, 0.05, 0.08, 0.93)
    shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    shade.mouse_filter = Control.MOUSE_FILTER_STOP
    add_child(shade)
    var panel := PanelContainer.new()
    panel.anchor_left = 0.03
    panel.anchor_top = 0.035
    panel.anchor_right = 0.97
    panel.anchor_bottom = 0.965
    add_child(panel)
    var layout := VBoxContainer.new()
    panel.add_child(layout)
    var title := Label.new()
    title.name = "Title"
    title.text = title_text if title_text != "" else "Vytvořit vlastní postavu — offline"
    title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    title.add_theme_font_size_override("font_size", 22)
    layout.add_child(title)
    var info := Label.new()
    info.name = "Info"
    info.text = info_text if info_text != "" else "Nová postava se přidá k domácnosti teprve po potvrzení. Rod, identita, tělo, vzhled i povaha jsou nezávislé."
    info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    layout.add_child(info)
    # C6c: náhoda se zámky, šablony a sdílecí kód (předvolby jdou do záložek Tělo a Obličej).
    _toolbox = Toolbox.new()
    _toolbox.draft_source = func(): return _session.draft()
    _toolbox.can_edit = func(): return _session.is_open()
    _toolbox.draft_requested.connect(_on_toolbox_draft)
    layout.add_child(_toolbox)
    # C6a: sdílený shell se záložkami (stejný jako v úpravě postavy).
    _shell = EditorShell.new()
    layout.add_child(_shell)
    _visual_preview = Preview.new()
    _shell.preview_slot().add_child(_visual_preview)
    # --- Tělo
    var basics := VBoxContainer.new()
    basics.name = "BodyBasics"
    _age = SpinBox.new()
    _age.name = "Age"
    _age.min_value = 18
    _age.max_value = 95
    _age.step = 1
    _label_field(basics, "Věk (18+)", _age)
    _age.value_changed.connect(_on_body_changed.bind("age"))
    _height = SpinBox.new()
    _height.name = "Height"
    _height.min_value = 145
    _height.max_value = 205
    _height.step = 1
    _height.suffix = " cm"
    _label_field(basics, "Výška", _height)
    _height.value_changed.connect(_on_body_changed.bind("height_cm"))
    _shell.add_to_tab("body", basics)
    _shell.add_to_tab("body", _toolbox.make_preset_row("body"))
    _shell.add_to_tab("face", _toolbox.make_preset_row("face"))
    # Skupiny vzhledu do vlastních záložek (jeden AppearanceEditor drží všechny posuvníky).
    var hosts := {}
    for entry in [["body", "body"], ["face", "face"], ["eyes", "face"], ["skin", "skin"], ["makeup", "skin"], ["hair", "hair"]]:
        var host := VBoxContainer.new()
        host.name = "AppearanceHost_" + String(entry[0])
        hosts[String(entry[0])] = host
        if String(entry[0]) == "hair":
            continue # vlasy až pod výběrem účesu
        _shell.add_to_tab(String(entry[1]), host)
    # --- Vlasy
    var hair_box := VBoxContainer.new()
    hair_box.name = "HairBasics"
    _hair = OptionButton.new()
    _hair.name = "HairStyle"
    for id in Schema.HAIR_STYLES:
        _hair.add_item(String(Schema.HAIR_STYLES[id]))
        _hair.set_item_metadata(_hair.item_count - 1, String(id))
    _label_field(hair_box, "Účes", _hair)
    _hair.item_selected.connect(_on_hair_selected)
    _shell.add_to_tab("hair", hair_box)
    _shell.add_to_tab("hair", hosts["hair"])
    _appearance = AppearanceEditor.new()
    _appearance.group_hosts = hosts
    _appearance.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _appearance.appearance_changed.connect(_on_appearance_changed)
    _shell.add_to_tab("body", _appearance)
    # --- Oblečení
    var clothing_box := VBoxContainer.new()
    clothing_box.name = "ClothingBasics"
    _style = OptionButton.new()
    _style.name = "ClothingStyle"
    _style.add_item("Výchozí oblečení")
    _style.set_item_metadata(0, "")
    for id in Wardrobe.names():
        _style.add_item(String(Wardrobe.STYLES[id]["label"]))
        _style.set_item_metadata(_style.item_count - 1, String(id))
    _label_field(clothing_box, "Styl oblečení", _style)
    _style.item_selected.connect(_on_style_selected)
    _shell.add_to_tab("clothing", clothing_box)
    var studio_button := Button.new()
    studio_button.name = "OpenClothingStudio"
    studio_button.text = "Dílna oblečení — vytvořit vlastní kus"
    studio_button.pressed.connect(_open_clothing_studio)
    _shell.add_to_tab("clothing", studio_button, true)
    # --- Identita
    var identity_box := VBoxContainer.new()
    identity_box.name = "IdentityBasics"
    # C7c: pole jmen s živou zpětnou vazbou filtru – stejná pravidla a limity jako validátor serveru (Schema).
    var idf: Dictionary = Schema.fields("identity")
    _first_field = NameField.new()
    _first_field.configure("FirstName", "Jméno", "name", int(idf["first_name"][1]), int(idf["first_name"][2]))
    _first = _first_field.line
    _label_field(identity_box, "Jméno", _first_field)
    _first.text_changed.connect(_on_name_changed.bind("first_name"))
    _last_field = NameField.new()
    _last_field.configure("LastName", "Příjmení", "name", int(idf["last_name"][1]), int(idf["last_name"][2]))
    _last = _last_field.line
    _label_field(identity_box, "Příjmení (nepovinné)", _last_field)
    _last.text_changed.connect(_on_name_changed.bind("last_name"))
    _nick_field = NameField.new()
    _nick_field.configure("Nickname", "Přezdívka", "text", 0, int(idf["nickname"][1]), "jak ti říkají blízcí")
    _nick = _nick_field.line
    _label_field(identity_box, "Přezdívka (nepovinné – oslovují tě tak jen blízcí)", _nick_field)
    _nick.text_changed.connect(_on_name_changed.bind("nickname"))
    _grammar = OptionButton.new()
    _grammar.name = "Grammar"
    for id in Schema.GRAMMAR:
        _grammar.add_item(String(Schema.GRAMMAR[id]))
        _grammar.set_item_metadata(_grammar.item_count - 1, String(id))
    _label_field(identity_box, "Gramatický rod", _grammar)
    _grammar.item_selected.connect(_on_identity_selected.bind("grammar"))
    _gender = OptionButton.new()
    _gender.name = "GenderIdentity"
    for id in Schema.GENDER_IDENTITY:
        _gender.add_item(String(Schema.GENDER_IDENTITY[id]))
        _gender.set_item_metadata(_gender.item_count - 1, String(id))
    _label_field(identity_box, "Genderová identita", _gender)
    _gender.item_selected.connect(_on_identity_selected.bind("gender_identity"))
    _shell.add_to_tab("identity", identity_box)
    _voice = VoiceEditor.new()
    _voice.voice_changed.connect(_on_voice_changed)
    _shell.add_to_tab("identity", _voice)
    # --- Povaha a Příběh (C7b): výrazné rysy + aspirace v záložce Povaha, zbytek v Příběhu.
    var pers_host := VBoxContainer.new()
    pers_host.name = "PersonalityPresets"
    _shell.add_to_tab("personality", pers_host)
    _story = StoryEditor.new()
    _story.personality_host = pers_host
    _story.story_changed.connect(_on_story_changed)
    _shell.add_to_tab("story", _story)
    _sliders = SliderEditor.new()
    _sliders.custom_minimum_size = Vector2(0, 370)
    _sliders.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _sliders.character_changed.connect(_on_sliders_changed)
    _shell.add_to_tab("personality", _sliders, true)
    _status = Label.new()
    _status.name = "Status"
    _status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    layout.add_child(_status)
    var buttons := GridContainer.new()
    buttons.name = "CreatorActions"
    _actions = buttons
    buttons.columns = 4
    buttons.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    layout.add_child(buttons)
    _undo = Button.new()
    _undo.name = "Undo"
    _undo.text = "Zpět"
    _undo.tooltip_text = "Zpět (Ctrl+Z)"
    _undo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _undo.pressed.connect(_on_undo)
    buttons.add_child(_undo)
    _redo = Button.new()
    _redo.name = "Redo"
    _redo.text = "Znovu"
    _redo.tooltip_text = "Znovu (Ctrl+Y nebo Ctrl+Shift+Z)"
    _redo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _redo.pressed.connect(_on_redo)
    buttons.add_child(_redo)
    _create = Button.new()
    _create.name = "CreateCharacter"
    _create.text = create_text if create_text != "" else "Vytvořit a hrát"
    _create.tooltip_text = _create.text + " (Ctrl+Enter)"
    _create.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _create.pressed.connect(_on_create)
    buttons.add_child(_create)
    var cancel := Button.new()
    cancel.name = "Cancel"
    cancel.text = "Zrušit"
    cancel.tooltip_text = "Zrušit (Esc)"
    cancel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    cancel.pressed.connect(_on_cancel)
    buttons.add_child(cancel)
    for root in [title, info, _toolbox, _status, buttons]:
        _shell.register_scale_root(root)
    get_viewport().size_changed.connect(_update_action_columns)
    _update_action_columns()
    _session.begin(_initial_source())
    _refresh()


## Výchozí nová postava, nebo (C8b) předaný koncept opravený validátorem s aktuálním nastavením obsahu.
func _initial_source() -> Resource:
    var source: Resource = CharacterData.create()
    if not initial_data.is_empty():
        var gs := get_node_or_null("/root/GameSettings")
        var mh: String = gs.mental_health_mode() if gs != null and gs.has_method("mental_health_mode") else "full"
        var r: Dictionary = Validator.validate(initial_data.duplicate(true), {"mode": "repair", "mental_health": mh})
        if not bool(r.get("fatal", false)):
            source.set_from_dict(r["data"])
            return source
    var initial: Dictionary = source.to_dict()
    initial["identity"]["first_name"] = "Alex"
    initial["identity"]["last_name"] = ""
    initial["personality"]["traits"] = ["aktivni"]
    source.set_from_dict(initial)
    return source


## Na úzkém okně (< 640 px) dva sloupce tlačítek – všechny akce zůstanou na obrazovce.
func _update_action_columns() -> void:
    if _actions != null:
        var columns := 2 if get_viewport_rect().size.x < 640.0 else 4
        if _actions.columns != columns:
            _actions.columns = columns


func _unhandled_key_input(event: InputEvent) -> void:
    if is_instance_valid(_clothing_studio) or not _session.is_open():
        return
    var key := event as InputEventKey
    if key == null or not key.pressed or key.echo:
        return
    if key.keycode == KEY_ESCAPE:
        _on_cancel()
    elif key.ctrl_pressed and key.keycode == KEY_Z and key.shift_pressed:
        _on_redo()
    elif key.ctrl_pressed and key.keycode == KEY_Y:
        _on_redo()
    elif key.ctrl_pressed and key.keycode == KEY_Z:
        _on_undo()
    elif key.ctrl_pressed and key.keycode in [KEY_ENTER, KEY_KP_ENTER]:
        _on_create()
    else:
        return
    get_viewport().set_input_as_handled()


func _label_field(parent: Node, caption: String, widget: Control) -> void:
    var label := Label.new()
    label.text = caption
    parent.add_child(label)
    widget.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    parent.add_child(widget)

func _select_metadata(button: OptionButton, value: String) -> void:
    for i in button.item_count:
        if String(button.get_item_metadata(i)) == value:
            button.select(i)
            return

func _refresh() -> void:
    if not _session.is_open():
        return
    var data: Dictionary = _session.draft()
    _first.text = String(data["identity"]["first_name"])
    _last.text = String(data["identity"]["last_name"])
    _nick.text = String(data["identity"].get("nickname", ""))
    _first_field.refresh()
    _last_field.refresh()
    _nick_field.refresh()
    _select_metadata(_grammar, String(data["identity"]["grammar"]))
    _select_metadata(_gender, String(data["identity"]["gender_identity"]))
    _select_metadata(_hair, String(data["hair"]["style"]))
    _story.load_data(data)
    _age.set_value_no_signal(float(data["body"]["age"]))
    _height.set_value_no_signal(float(data["body"]["height_cm"]))
    _visual_preview.show_draft(data)
    var cd := CharacterData.new()
    cd.set_from_dict(data)
    _sliders.load_character(cd)
    _appearance.load_data(data)
    _voice.load_data(data)
    _undo.disabled = not _session.can_undo()
    _redo.disabled = not _session.can_redo()

func _push(data: Dictionary, description: String, redraw_sliders := true, coalesce := "") -> void:
    if not _session.replace_draft(data, description, coalesce):
        return
    if redraw_sliders:
        _refresh()
    else:
        _visual_preview.show_draft(data)
        _undo.disabled = not _session.can_undo()
        _redo.disabled = not _session.can_redo()
    _status.text = ""
    _cancel_pending_submit()

func _on_name_changed(value: String, field: String) -> void:
    if not _session.is_open():
        return
    var data: Dictionary = _session.draft()
    data["identity"][field] = value
    _push(data, "Name", false)

func _on_identity_selected(index: int, field: String) -> void:
    var button: OptionButton = _grammar if field == "grammar" else _gender
    if index < 0 or index >= button.item_count:
        return
    var data: Dictionary = _session.draft()
    data["identity"][field] = button.get_item_metadata(index)
    _push(data, "Identity")

func _on_body_changed(value: float, field: String) -> void:
    var data: Dictionary = _session.draft()
    data["body"][field] = int(value) if field == "age" else value
    _push(data, "Body")

func _on_hair_selected(index: int) -> void:
    if index < 0 or index >= _hair.item_count:
        return
    var data: Dictionary = _session.draft()
    data["hair"]["style"] = _hair.get_item_metadata(index)
    _push(data, "Hair")

## C7b: změny ze sekce Povaha a příběh. StoryEditor.apply_changes slučuje jen pole z bílé listiny;
## celý koncept stejně znovu validuje Main.create_offline_character (strict + nastavení obsahu).
func _on_story_changed(changes: Dictionary, description: String, coalesce: String) -> void:
    if not _session.is_open():
        return
    var data: Dictionary = _session.draft()
    if not StoryEditor.apply_changes(data, changes):
        return
    # Předvolba rysů mění i spojité posuvníky → překreslit je; texty a výběry ne (kurzor zůstane na místě).
    var redraw: bool = changes.has("personality") and (changes["personality"] as Dictionary).has("trait_levels")
    _push(data, description, redraw, coalesce)


func _on_style_selected(index: int) -> void:
    if index < 0 or index >= _style.item_count:
        return
    var key: String = String(_style.get_item_metadata(index))
    if key.is_empty():
        return
    var changed: Dictionary = Wardrobe.apply_to_character(_session.draft(), key, "bezne")
    _push(changed, "Wardrobe")

func _on_appearance_changed(group: String, key: String, value: Variant) -> void:
    if not _session.is_open() or group not in AppearanceEditor.GROUP_ORDER:
        return
    var fields: Dictionary = Schema.fields(group)
    if not fields.has(key):
        return
    var spec: Array = fields[key]
    if (spec[0] == "f" and (typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT)) or (spec[0] == "e" and (typeof(value) != TYPE_STRING or not spec[1].has(value))):
        return
    var data: Dictionary = _session.draft()
    data[group][key] = value
    _push(data, "Appearance: " + group + "." + key, false)


## Hlas: jen známá číselná pole skupiny voice; rozsahy ještě jednou ověří validátor při Vytvořit.
func _on_voice_changed(key: String, value: float) -> void:
    if not _session.is_open() or not Schema.fields("voice").has(key) or not is_finite(value):
        return
    var data: Dictionary = _session.draft()
    data["voice"][key] = value
    _push(data, "Voice: " + key, false, "voice:" + key)


func _on_sliders_changed(group: String, _key: String, _value: float) -> void:
    if not _session.is_open():
        return
    var data: Dictionary = _session.draft()
    var edited: Dictionary = _sliders.character.to_dict()
    var section: String = "personality" if group in ["trait_levels", "hexaco", "worldview", "values", "pers_scalar"] else "mind"
    if group == "mind_belief" and _key == "self_defectiveness":
        data["mind"][_key] = float(edited["mind"].get(_key, 0.0))
    elif group == "pers_scalar" and Schema.fields("personality").has(_key):
        data["personality"][_key] = edited["personality"].get(_key, Schema.default_value(Schema.fields("personality")[_key]))
    elif group == "mind_enum" and Schema.fields("mind").has(_key):
        data["mind"][_key] = edited["mind"].get(_key, Schema.default_value(Schema.fields("mind")[_key]))
    else:
        data[section][group] = edited[section][group].duplicate(true)
    _push(data, "Slider", false)

## C6c: náhoda, předvolba nebo šablona – nový koncept jako jeden krok Zpět; celý ho znovu validuje Vytvořit.
func _on_toolbox_draft(data: Dictionary, description: String) -> void:
    if not _session.is_open():
        return
    _push(data, description)


func _on_undo() -> void:
    _session.undo()
    _refresh()
    _cancel_pending_submit()

func _on_redo() -> void:
    _session.redo()
    _refresh()
    _cancel_pending_submit()


# ---------------------------------------------------------------- potvrzení (C8b: počká na náhled)

## Staví se ještě náhled (účes nebo oblečení ve vlákně)?
func preview_busy() -> bool:
    if preview_busy_override.is_valid():
        return bool(preview_busy_override.call())
    return _visual_preview != null and _visual_preview.assets_pending()


func submit_pending() -> bool:
    return _submit_wait_started >= 0


func _on_create() -> void:
    if not _session.is_open() or submit_pending():
        return
    if wait_for_preview and preview_busy():
        _submit_wait_started = Time.get_ticks_msec()
        _create.disabled = true
        _status.text = "Dokončuji náhled účesu a oblečení – postava se potvrdí, jakmile bude hotový…"
        set_process(true)
        return
    last_submit_wait_ms = -1
    last_submit_timed_out = false
    _submit()


func _process(_delta: float) -> void:
    if not submit_pending():
        set_process(false)
        return
    var waited := Time.get_ticks_msec() - _submit_wait_started
    var busy := preview_busy()
    if busy and waited < preview_wait_max_ms:
        return
    _submit_wait_started = -1
    set_process(false)
    _create.disabled = false
    last_submit_wait_ms = waited
    last_submit_timed_out = busy
    if busy:
        # Náhled se nestihl dostavět (pomalý disk, chybějící asset) – postava je platná i bez něj;
        # hra si účes a oblečení dostaví sama.
        _status.text = "Náhled se nestihl dostavět – postava se potvrdí i tak."
    _submit()


## Úprava během čekání ruší odeslání: potvrdit se má to, co hráč vidí, ne starší koncept.
func _cancel_pending_submit() -> void:
    if not submit_pending():
        return
    _submit_wait_started = -1
    set_process(false)
    _create.disabled = false
    _status.text = "Postava se mezitím změnila – potvrď ji prosím znovu."


func _submit() -> void:
    var result: Dictionary
    if submit_handler.is_valid():
        var raw = submit_handler.call(_session.draft())
        result = raw if typeof(raw) == TYPE_DICTIONARY else {"ok": false, "reason": "invalid"}
    elif main != null:
        result = main.create_offline_character(_session.draft())
    else:
        return
    if not result.get("ok", false):
        _status.text = "Postavu nelze vytvořit: " + String(result.get("reason", "invalid"))
        if result.has("errors"):
            _status.text += " · " + ", ".join(result["errors"])
        return
    _session.cancel()
    if not submit_handler.is_valid() and main != null and main.hud != null and is_instance_valid(main.hud):
        main.hud.show_notice("Postava vytvořena. Teď můžeš hrát a upravovat ji.")
    closed.emit(true)
    queue_free()

func _on_cancel() -> void:
    _submit_wait_started = -1
    _session.cancel()
    closed.emit(false)
    queue_free()

func _exit_tree() -> void:
    _session.cancel()


func _open_clothing_studio() -> void:
    if not _session.is_open() or is_instance_valid(_clothing_studio): return
    var studio := ClothingStudio.new()
    studio.open_design(_session.draft(), "top", "bezne")
    studio.design_applied.connect(_on_custom_garment)
    add_child(studio)
    _clothing_studio = studio
    _shell.blocking_overlay = studio

func _on_custom_garment(recipe: Dictionary) -> void:
    if not _session.is_open(): return
    var draft := GarmentDesign.put_on_character(_session.draft(), recipe, "bezne")
    if not draft.is_empty(): _push(draft, "Custom garment " + str(recipe.name))
