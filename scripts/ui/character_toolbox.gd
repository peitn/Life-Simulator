extends VBoxContainer
## C6c – nástroje editoru postavy: náhodná postava se zámky, šablony (soubor / sdílecí kód) a neutrální
## předvolby stavby a obličeje (řádky předvoleb panel vloží do záložek Tělo a Obličej).
## Sdílí tvorba i úprava postavy. Nic nezapisuje do živé postavy: hotový nový koncept pošle signálem
## draft_requested a panel ho vloží do své transakce (Zpět/Znovu, Použít/Vytvořit, serverová validace).
## Logika je v CharacterPresets; tady je jen ovládání a texty.

const Presets := preload("res://scripts/character/character_presets.gd")
const Codec := preload("res://scripts/character/character_codec.gd")
const Schema := preload("res://scripts/character/character_schema.gd")

signal draft_requested(data: Dictionary, description: String)

## Panel dodá aktuální koncept (Callable → Dictionary) a volitelně hradlo úprav (Callable → bool).
var draft_source: Callable
var can_edit: Callable
## Skupiny, které tento editor nesmí měnit (úprava postavy: identita/jméno jsou uzamčené).
var protected_groups: Array = []
## Testy mohou vnutit nastavení a seed náhody (-1 = náhodný seed).
var settings_override: Node
var next_seed := -1
var last_seed := -1

var _body: VBoxContainer
var _toggle: Button
var _status: Label
var _locks := {}          # cesta → CheckBox
var _scope: OptionButton
var _scope_hint: Label
var _include_mind: CheckBox
var _name_edit: LineEdit
var _template_list: OptionButton
var _code: LineEdit
var _editable := true
var _preset_pickers: Array = []
var _built := false


func _init() -> void:
	name = "CharacterToolbox"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_build()


func _build() -> void:
	if _built:
		return
	_built = true
	_toggle = Button.new()
	_toggle.name = "ToolboxToggle"
	_toggle.toggle_mode = true
	_toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_toggle.tooltip_text = "Náhodná postava se zámky, uložení a sdílení šablony."
	_toggle.toggled.connect(set_expanded)
	add_child(_toggle)
	_body = VBoxContainer.new()
	_body.name = "ToolboxBody"
	add_child(_body)
	# --- náhoda
	var row := HFlowContainer.new()
	row.name = "RandomRow"
	_body.add_child(row)
	var rnd := Button.new()
	rnd.name = "RandomCharacter"
	rnd.text = "Náhodná postava"
	rnd.tooltip_text = "Vylosuje postavu s rozumným rozložením. Zamčené části zůstanou. Zpět (Ctrl+Z) vrátí předchozí."
	rnd.pressed.connect(func(): randomize_character(false))
	row.add_child(rnd)
	var rnd_look := Button.new()
	rnd_look.name = "RandomLook"
	rnd_look.text = "Náhodný jen vzhled"
	rnd_look.tooltip_text = "Vylosuje jen vzhled a hlas; jméno, identita, povaha a příběh zůstanou."
	rnd_look.pressed.connect(func(): randomize_character(true))
	row.add_child(rnd_look)
	var lock_head := Label.new()
	lock_head.text = "Zamknout při náhodě:"
	_body.add_child(lock_head)
	var flow := HFlowContainer.new()
	flow.name = "LockGroups"
	_body.add_child(flow)
	for g in Presets.LOCK_GROUPS:
		_add_lock(flow, String(g), String(Presets.LOCK_GROUPS[g]))
	var flow2 := HFlowContainer.new()
	flow2.name = "LockFields"
	_body.add_child(flow2)
	for p in Presets.LOCK_FIELDS:
		_add_lock(flow2, String(p), String(Presets.LOCK_FIELDS[p]))
	# --- šablony
	var thead := Label.new()
	thead.text = "Šablona postavy"
	thead.add_theme_font_size_override("font_size", 17)
	_body.add_child(thead)
	_scope = OptionButton.new()
	_scope.name = "TemplateScope"
	_scope.add_item("Jen vzhled a hlas")
	_scope.set_item_metadata(0, "look")
	_scope.add_item("Celá postava (i soukromé údaje)")
	_scope.set_item_metadata(1, "full")
	_scope.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scope.item_selected.connect(func(_i): _update_scope_hint())
	_body.add_child(_scope)
	_scope_hint = Label.new()
	_scope_hint.name = "TemplateScopeHint"
	_scope_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(_scope_hint)
	_include_mind = CheckBox.new()
	_include_mind.name = "TemplateIncludeMind"
	_include_mind.text = "Zahrnout i duševní zdraví (predispozice, těžké zkušenosti)"
	_include_mind.tooltip_text = "Jen pro tebe nebo lidi, kterým věříš. Bez zaškrtnutí se tyto údaje nesdílí ani nepřebírají."
	_include_mind.toggled.connect(func(_on): _update_scope_hint())
	_body.add_child(_include_mind)
	var save_row := HFlowContainer.new()
	save_row.name = "TemplateSaveRow"
	_body.add_child(save_row)
	_name_edit = LineEdit.new()
	_name_edit.name = "TemplateName"
	_name_edit.placeholder_text = "Název šablony"
	_name_edit.max_length = 40
	_name_edit.custom_minimum_size = Vector2(160, 0)
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_row.add_child(_name_edit)
	var save := Button.new()
	save.name = "SaveTemplate"
	save.text = "Uložit šablonu"
	save.pressed.connect(func(): save_template(_name_edit.text))
	save_row.add_child(save)
	var load_row := HFlowContainer.new()
	load_row.name = "TemplateLoadRow"
	_body.add_child(load_row)
	_template_list = OptionButton.new()
	_template_list.name = "TemplateList"
	_template_list.custom_minimum_size = Vector2(160, 0)
	_template_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_template_list.clip_text = true
	load_row.add_child(_template_list)
	var load_btn := Button.new()
	load_btn.name = "LoadTemplate"
	load_btn.text = "Načíst šablonu"
	load_btn.pressed.connect(func():
		var i := _template_list.selected
		if i >= 0 and _template_list.get_item_metadata(i) != null:
			load_template(String(_template_list.get_item_metadata(i))))
	load_row.add_child(load_btn)
	var code_row := HFlowContainer.new()
	code_row.name = "ShareCodeRow"
	_body.add_child(code_row)
	_code = LineEdit.new()
	_code.name = "ShareCode"
	_code.placeholder_text = "Sdílecí kód LSC1.… (vlož sem cizí kód)"
	_code.max_length = Schema.MAX_CODE_LEN * 2
	_code.custom_minimum_size = Vector2(160, 0)
	_code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_row.add_child(_code)
	var make := Button.new()
	make.name = "MakeCode"
	make.text = "Vytvořit kód"
	make.pressed.connect(func(): make_code())
	code_row.add_child(make)
	var copy := Button.new()
	copy.name = "CopyCode"
	copy.text = "Kopírovat"
	copy.pressed.connect(_copy_code)
	code_row.add_child(copy)
	var imp := Button.new()
	imp.name = "ImportCode"
	imp.text = "Načíst z kódu"
	imp.pressed.connect(func(): import_code(_code.text))
	code_row.add_child(imp)
	_status = Label.new()
	_status.name = "ToolboxStatus"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(_status)
	_update_scope_hint()
	refresh_templates()
	set_expanded(false)


func _ready() -> void:
	var gs := _settings()
	if gs != null and gs.has_signal("changed") and not gs.changed.is_connected(_on_setting_changed):
		gs.changed.connect(_on_setting_changed)
	apply_protection()


func _exit_tree() -> void:
	var gs := _settings()
	if gs != null and gs.has_signal("changed") and gs.changed.is_connected(_on_setting_changed):
		gs.changed.disconnect(_on_setting_changed)


func _add_lock(parent: Node, path: String, caption: String) -> void:
	var cb := CheckBox.new()
	cb.name = "Lock_" + path.replace(".", "_")
	cb.text = caption
	cb.tooltip_text = "Zamčené zůstane při náhodě beze změny."
	parent.add_child(cb)
	_locks[path] = cb


# ------------------------------------------------------------------ veřejné API (UI i testy)

func set_expanded(on: bool) -> void:
	if on and not _body.visible:
		refresh_templates()   # šablony mohly přibýt jinde (jiný editor, ruční kopie souboru)
	_body.visible = on
	_toggle.set_pressed_no_signal(on)
	_toggle.text = "Náhoda, předvolby a šablony " + ("▾" if on else "▸")


func expanded() -> bool:
	return _body.visible


## Zakáže/povolí všechny akce (síťové hradlo, čekání na server). Zámky a název jdou měnit vždy.
func set_editable(on: bool) -> void:
	_editable = on
	for n in ["RandomCharacter", "RandomLook", "LoadTemplate", "ImportCode"]:
		var b := find_child(n, true, false) as Button
		if b != null:
			b.disabled = not on
	for p in _preset_pickers:
		if is_instance_valid(p):
			(p as OptionButton).disabled = not on


## Chráněné skupiny se v UI zamknou natrvalo (zaškrtnuté a zašedlé).
func apply_protection() -> void:
	for path in _locks:
		var cb: CheckBox = _locks[path]
		var group := String(path).split(".")[0]
		var prot := protected_groups.has(group)
		cb.disabled = prot
		if prot:
			cb.set_pressed_no_signal(true)
			cb.tooltip_text = "V úpravě postavy se tato část náhodou nemění."


func set_lock(path: String, on: bool) -> bool:
	if not _locks.has(path):
		return false
	(_locks[path] as CheckBox).button_pressed = on
	return true


func locks() -> Array:
	var out: Array = []
	for path in _locks:
		if (_locks[path] as CheckBox).button_pressed:
			out.append(path)
	return out


## Duševní zdraví v šabloně: jen rozsah Celá postava, zapnutá témata a výslovné zaškrtnutí.
func include_mind() -> bool:
	return scope() == "full" and _mh() != "off" and _include_mind.button_pressed


func set_include_mind(on: bool) -> void:
	_include_mind.button_pressed = on


func scope() -> String:
	return String(_scope.get_item_metadata(_scope.selected)) if _scope.selected >= 0 else "look"


func set_scope(value: String) -> void:
	_scope.select(1 if value == "full" else 0)
	_update_scope_hint()


func status_text() -> String:
	return _status.text


func code_text() -> String:
	return _code.text


func set_code_text(t: String) -> void:
	_code.text = t


func randomize_character(look_only := false) -> bool:
	if not _ready_to_edit():
		return false
	var seed_value := next_seed if next_seed >= 0 else int(Time.get_ticks_usec() ^ randi()) & 0x7fffffff
	next_seed = -1
	last_seed = seed_value
	var d := Presets.randomize(_draft(), locks(), seed_value, protected_groups, look_only)
	if d.is_empty():
		return false
	draft_requested.emit(d, "Náhodná postava" if not look_only else "Náhodný vzhled")
	_set_status("Vylosováno (č. %d). Zpět (Ctrl+Z) vrátí předchozí podobu." % seed_value)
	return true


## Řádek s předvolbou pro záložku: kind "body" | "face". Panel ho vloží na začátek záložky.
func make_preset_row(kind: String) -> Control:
	# Popisek nad nabídkou (ne vedle): na 320 px a velkém měřítku UI se nic nevytlačí z okna.
	var row := VBoxContainer.new()
	row.name = "PresetRow_" + kind
	var lab := Label.new()
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lab.text = "Předvolba stavby:" if kind == "body" else "Předvolba obrysu obličeje:"
	row.add_child(lab)
	var ob := OptionButton.new()
	ob.name = "BodyPreset" if kind == "body" else "FacePreset"
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ob.clip_text = true
	ob.tooltip_text = ("Mění jen kostru, svaly, tuk, ramena a pas – výšku, rod ani identitu ne." if kind == "body"
		else "Mění jen obrys hlavy, čelisti, brady a tváří – nos, oči, rty ani kůži ne.")
	ob.add_item("— vyber —")
	ob.set_item_metadata(0, "")
	var catalog: Dictionary = Presets.BODY_PRESETS if kind == "body" else Presets.FACE_PRESETS
	for id in catalog:
		ob.add_item(String(catalog[id]["label"]))
		ob.set_item_metadata(ob.item_count - 1, String(id))
	ob.item_selected.connect(func(i: int):
		var id := String(ob.get_item_metadata(i))
		ob.select(0)
		if id != "":
			apply_preset(kind, id))
	row.add_child(ob)
	_preset_pickers.append(ob)
	return row


func apply_preset(kind: String, id: String) -> bool:
	if not _ready_to_edit():
		return false
	var d: Dictionary = Presets.apply_body_preset(_draft(), id) if kind == "body" else Presets.apply_face_preset(_draft(), id)
	if d.is_empty():
		return false
	var catalog: Dictionary = Presets.BODY_PRESETS if kind == "body" else Presets.FACE_PRESETS
	draft_requested.emit(d, "Předvolba: " + String(catalog[id]["label"]))
	_set_status("Předvolba „%s“ použita – jemně dolaď posuvníky." % String(catalog[id]["label"]))
	return true


func make_code() -> String:
	var d := _draft()
	if d.is_empty():
		return ""
	var code := Codec.encode_code(Presets.export_template(d, scope(), _mh(), include_mind()))
	if code.length() > Schema.MAX_CODE_LEN:
		_set_status("Postava je na sdílecí kód příliš velká – ulož ji jako soubor.")
		return ""
	_code.text = code
	_set_status("Kód vytvořen (%s, %d znaků)." % ["celá postava" if scope() == "full" else "jen vzhled", code.length()])
	return code


func import_code(code: String) -> bool:
	if not _ready_to_edit():
		return false
	if code.strip_edges() == "":
		_set_status("Vlož kód postavy.")
		return false
	return _merge(Presets.decode(code, _mh()), "Načteno z kódu")


func save_template(raw_name: String) -> bool:
	var fname := Presets.template_file_name(raw_name)
	if fname == "":
		_set_status("Zadej název šablony (písmena nebo číslice).")
		return false
	var d := _draft()
	if d.is_empty():
		return false
	var err := Codec.save_file(Presets.export_template(d, scope(), _mh(), include_mind()), fname)
	if err != OK:
		_set_status("Šablonu nejde uložit (chyba %d)." % err)
		return false
	refresh_templates(Codec.DIR + fname)
	_set_status("Šablona uložena: %s (%s)." % [fname, "celá postava" if scope() == "full" else "jen vzhled"])
	return true


func load_template(path: String) -> bool:
	if not _ready_to_edit():
		return false
	return _merge(Presets.load_template_file(path, _mh()), "Načtena šablona " + path.get_file())


func refresh_templates(select_path := "") -> void:
	_template_list.clear()
	var files := Presets.template_files()
	if files.is_empty():
		_template_list.add_item("(žádné uložené šablony)")
		_template_list.set_item_metadata(0, null)
		_template_list.disabled = true
		return
	_template_list.disabled = false
	for p in files:
		_template_list.add_item(String(p).get_file().get_basename())
		_template_list.set_item_metadata(_template_list.item_count - 1, String(p))
		if String(p) == select_path:
			_template_list.select(_template_list.item_count - 1)


# ------------------------------------------------------------------ interní

func _merge(result: Dictionary, description: String) -> bool:
	if not bool(result.get("ok", false)):
		var errs: PackedStringArray = result.get("errors", PackedStringArray())
		_set_status("Nelze načíst: " + (errs[0] if errs.size() > 0 else "neplatná data"))
		return false
	var d := Presets.merge_template(_draft(), result["data"], scope(), protected_groups, include_mind())
	if d.is_empty():
		_set_status("Šablona nic neobsahuje.")
		return false
	draft_requested.emit(d, description)
	var note := "Načteno (%s)." % ("celá postava" if scope() == "full" else "jen vzhled")
	var warns: PackedStringArray = result.get("warnings", PackedStringArray())
	if warns.size() > 0:
		note += " Opraveno %d hodnot mimo rozsah." % warns.size()
	if scope() == "full" and not protected_groups.is_empty():
		note += " Identita a jméno se v úpravě postavy nemění."
	_set_status(note)
	return true


func _ready_to_edit() -> bool:
	if not _editable:
		_set_status("Teď nejde upravovat (čeká se na server nebo je úprava uzamčená).")
		return false
	if can_edit.is_valid() and can_edit.call() != true:
		_set_status("Teď nejde upravovat.")
		return false
	return draft_source.is_valid()


func _draft() -> Dictionary:
	if not draft_source.is_valid():
		return {}
	var d = draft_source.call()
	return (d as Dictionary).duplicate(true) if d is Dictionary else {}


func _copy_code() -> void:
	if _code.text == "":
		make_code()
	if _code.text != "" and DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		DisplayServer.clipboard_set(_code.text)
		_set_status("Kód zkopírován do schránky.")


func _update_scope_hint() -> void:
	_include_mind.visible = scope() == "full" and _mh() != "off"
	if scope() == "full":
		var mind_note := " Duševní zdraví se nezahrne (témata jsou vypnutá)." if _mh() == "off" else (" Včetně predispozic a těžkých zkušeností." if _include_mind.button_pressed else " Duševní zdraví jen se zaškrtnutím níže.")
		_scope_hint.text = "Celá postava obsahuje i jméno, orientaci, povahu a příběh. Sdílej jen s lidmi, kterým věříš." + mind_note
	else:
		_scope_hint.text = "Jen vzhled a hlas: žádné jméno, identita, povaha ani příběh."


func _set_status(t: String) -> void:
	_status.text = t


func _mh() -> String:
	var gs := _settings()
	if gs != null and gs.has_method("mental_health_mode"):
		return String(gs.mental_health_mode())
	return "full"


func _settings() -> Node:
	if settings_override != null and is_instance_valid(settings_override):
		return settings_override
	if is_inside_tree():
		return get_node_or_null("/root/GameSettings")
	var ml := Engine.get_main_loop() as SceneTree
	return ml.root.get_node_or_null("GameSettings") if ml != null else null


func _on_setting_changed(key: String) -> void:
	if key == "mental_health":
		_update_scope_hint()
