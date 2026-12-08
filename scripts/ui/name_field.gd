extends VBoxContainer
## NameField (C7c) – textové pole jména / příjmení / přezdívky s ŽIVOU zpětnou vazbou filtru.
## Používá přesně stejná pravidla jako validátor serveru (CharacterValidator.name_problem / text_problem),
## takže co UI pustí, server přijme, a co server odmítne, UI vysvětlí předem:
##  - co je špatně („obsahuje skryté nebo řídicí znaky“, „obsahuje nepovolený znak „@““, „má mezery navíc“…),
##  - návrh opravy z clean_name / clean_text a tlačítko „Použít návrh“ (nic se neopravuje potichu – strict
##    tvorba postavy by vadné jméno odmítla, tak má hráč vidět proč a jak to spravit).
## Skryté znaky se v hlášce nikdy nevypisují (ani jako kód) – jen se řekne, že tam jsou.
## `line` je běžný LineEdit (panely na něj dál napojují vlastní signály a čtou `.text`).

const CV := preload("res://scripts/character/character_validator.gd")

signal suggestion_applied(value: String)

var line := LineEdit.new()
var feedback := Label.new()
var fix_button := Button.new()
var caption := "Jméno"
var kind := "name"   # "name" (pravidla jména) | "text" (volný text, např. přezdívka)
var min_len := 1
var max_len := 24
## Aktuální problém ("" = v pořádku) a návrh opravy ("" = žádný použitelný).
var problem := ""
var suggestion := ""


func _init() -> void:
	add_theme_constant_override("separation", 2)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(line)
	var row := HBoxContainer.new()
	row.name = "FeedbackRow"
	feedback.name = "Feedback"
	feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feedback.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	feedback.add_theme_color_override("font_color", Color(0.93, 0.62, 0.45))
	row.add_child(feedback)
	fix_button.name = "UseSuggestion"
	fix_button.text = "Použít návrh"
	fix_button.custom_minimum_size = Vector2(0, 24)
	fix_button.pressed.connect(apply_suggestion)
	row.add_child(fix_button)
	add_child(row)
	line.text_changed.connect(_on_text_changed)
	_update("")


## p_name = jméno uzlu LineEdit (testy a panely ho hledají), p_caption = popisek do hlášek.
func configure(p_name: String, p_caption: String, p_kind: String, p_min: int, p_max: int, placeholder := "") -> void:
	name = p_name + "Field"
	line.name = p_name
	caption = p_caption
	kind = p_kind if p_kind in ["name", "text"] else "name"
	min_len = maxi(p_min, 0)
	max_len = maxi(p_max, 1)
	# O něco delší limit než pravidlo, aby hráč viděl hlášku „je delší než…“ místo tichého oříznutí vkládaného textu.
	line.max_length = max_len + 8
	line.placeholder_text = placeholder
	refresh()


## Po programovém nastavení `line.text` (LineEdit v tom případě nevysílá text_changed).
func refresh() -> void:
	_update(line.text)


func apply_suggestion() -> void:
	if suggestion == "" and not (min_len == 0 and problem != ""):
		return
	line.text = suggestion
	line.caret_column = line.text.length()
	_update(line.text)
	# Panel se dozví změnu stejnou cestou jako při psaní.
	line.text_changed.emit(line.text)
	suggestion_applied.emit(line.text)


func is_valid() -> bool:
	return problem == ""


func _on_text_changed(t: String) -> void:
	_update(t)


func _check(t: String) -> String:
	return CV.name_problem(t, min_len, max_len) if kind == "name" else CV.text_problem(t, max_len, false)


func _clean(t: String) -> String:
	return CV.clean_name(t, max_len) if kind == "name" else CV.clean_text(t, max_len, false)


func _update(t: String) -> void:
	problem = _check(t)
	suggestion = ""
	if problem == "":
		feedback.text = ""
		feedback.visible = false
		fix_button.visible = false
		line.tooltip_text = ""
		line.set("accessibility_description", caption)
		return
	var msg := ""
	if t.length() == 0:
		msg = "%s je povinné." % caption
	else:
		var c := _clean(t)
		if c != t and _check(c) == "" and (c != "" or min_len == 0):
			suggestion = c
		if suggestion != "":
			msg = "%s %s. Návrh: „%s“." % [caption, problem, suggestion]
		elif min_len == 0 and _check("") == "":
			msg = "%s %s – po vyčištění nic nezbude, pole se vyprázdní." % [caption, problem]
		else:
			msg = "%s %s – takhle nepůjde uložit, zkus jiné." % [caption, problem]
	feedback.text = msg
	feedback.visible = true
	fix_button.visible = suggestion != "" or (min_len == 0 and t.length() > 0)
	line.tooltip_text = msg
	line.set("accessibility_description", caption + ": " + msg)
