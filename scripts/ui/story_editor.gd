extends VBoxContainer
## StoryEditor (C7b) – sekce „Povaha a příběh“ v tvorbě i úpravě postavy.
##
## Edituje jen tato pole CharacterData (ALLOWED – bílá listina, nic jiného nikdy neposílá):
##   personality.traits / trait_levels / aspirations,
##   story.family / childhood / past_work / hometown / backstory,
##   mind.traumas (jen když nastavení obsahu povoluje témata duševního zdraví).
##
## Pravidla:
##  - Výrazné rysy jsou PŘEDVOLBA nad spojitými posuvníky (schéma v8): rozpočet Schema.TRAIT_BUDGET bodů,
##    konflikty z Traits.CONFLICTS, 1–5 rysů. Když postava už má spojité úrovně (trait_levels), zapnutí rysu
##    zvedne jeho úroveň aspoň na 0,75 a vypnutí ji sníží nejvýš na 0,25 – předvolba a posuvníky si tak
##    nikdy neodporují (simulace bere rys od 0,5).
##  - Těžké zkušenosti (traumata) se při vypnutých tématech duševního zdraví vůbec nenabízejí; jinak jsou
##    sbalené za tlačítkem, s obsahovou poznámkou a poctivým popisem dopadu. Nikdy se nelosují ani
##    nepředvyplňují.
##  - Texty (rodné město, příběh) prochází stejným filtrem jako validátor (řídicí, bidi a neviditelné znaky,
##    délka) už při psaní; server je stejně znovu validuje (strict).
##  - Vše je ovladatelné klávesnicí: každý prvek má fokus a při fokusu/najetí ukáže vysvětlení v panelu
##    „Co to dělá“ (nejen v tooltipu, který se z klávesnice neotevře).
##
## Signál story_changed(changes, description, coalesce): changes = {skupina: {pole: nová hodnota}};
## panel ho slučuje do konceptu přes apply_changes() (opět jen bílá listina).

signal story_changed(changes: Dictionary, description: String, coalesce: String)

const Schema := preload("res://scripts/character/character_schema.gd")
const Validator := preload("res://scripts/character/character_validator.gd")
const Traits := preload("res://scripts/sim/traits.gd")
const Effects := preload("res://scripts/character/story_effects.gd")

const ALLOWED := {
	"personality": ["traits", "trait_levels", "aspirations"],
	"story": ["family", "childhood", "past_work", "hometown", "backstory"],
	"mind": ["traumas"],
}
const LEVEL_ON := 0.75
const LEVEL_OFF := 0.25
const HOMETOWN_MAX := 40
const BACKSTORY_MAX := 600

const COLOR_HEAD := Color(0.86, 0.80, 0.70)
const COLOR_HINT := Color(0.70, 0.69, 0.66)
const COLOR_WARN := Color(0.88, 0.62, 0.52)

## Pro testy: přepíše režim z GameSettings ("" = číst z nastavení).
var mental_health_override := ""

var _built := false
var _editable := true
var _data := {"personality": {}, "story": {}, "mind": {}}
var _trait_boxes := {}
var _asp_boxes := {}
var _work_boxes := {}
var _trauma_boxes := {}
var _family: OptionButton
var _childhood: OptionButton
var _hometown: LineEdit
var _backstory: TextEdit
var _backstory_count: Label
var _budget: Label
var _career_hint: Label
var _explain: Label
var _status: Label
var _trauma_toggle: Button
var _trauma_box: VBoxContainer
var _trauma_off: Label
var _trauma_open := false
var _syncing := false
## C6a: kontejner záložky „Povaha“. Když je nastaven (před stavbou), výrazné rysy a aspirace se postaví
## do něj (s vlastním panelem „Co to dělá“ a stavovým řádkem); zbytek (Příběh, těžké zkušenosti) zůstává zde.
var personality_host: Container = null
var _into: Node
var _explain_pers: Label
var _status_pers: Label


func _init() -> void:
	name = "StoryEditor"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _ready() -> void:
	_ensure_built()
	var gs := _settings()
	if gs != null and gs.has_signal("changed") and not gs.changed.is_connected(_on_setting_changed):
		gs.changed.connect(_on_setting_changed)
	_update_gating()


func _exit_tree() -> void:
	var gs := _settings()
	if gs != null and gs.has_signal("changed") and gs.changed.is_connected(_on_setting_changed):
		gs.changed.disconnect(_on_setting_changed)


# ------------------------------------------------------------------ čistá pravidla (testovatelná)

## Přepnutí výrazného rysu. Vrací {ok, reason, traits, trait_levels}; vstup nemění.
## reason: "" | "unknown" | "max" | "min" | "budget" | "conflict:<id>"
static func toggle_trait(pers: Dictionary, id: String, on: bool) -> Dictionary:
	var traits: Array = []
	for t in (pers.get("traits", []) if typeof(pers.get("traits", [])) == TYPE_ARRAY else []):
		if typeof(t) == TYPE_STRING and Schema.TRAIT_COST.has(t) and not traits.has(t):
			traits.append(t)
	var levels: Dictionary = {}
	var raw_levels = pers.get("trait_levels", {})
	if typeof(raw_levels) == TYPE_DICTIONARY:
		levels = raw_levels.duplicate()
	var res := {"ok": false, "reason": "", "traits": traits.duplicate(), "trait_levels": levels.duplicate()}
	if not Schema.TRAIT_COST.has(id) or not Traits.DEFS.has(id):
		res["reason"] = "unknown"
		return res
	if on:
		if not traits.has(id):
			if traits.size() >= Schema.MAX_TRAITS:
				res["reason"] = "max"
				return res
			for other in traits:
				if Traits.conflicts_with(id, [other]):
					res["reason"] = "conflict:" + String(other)
					return res
			if Schema.trait_cost(traits + [id]) > Schema.TRAIT_BUDGET:
				res["reason"] = "budget"
				return res
			traits.append(id)
		if not levels.is_empty():
			levels[id] = Validator.quant(maxf(float(levels.get(id, 0.0)), LEVEL_ON))
	else:
		if traits.has(id):
			if traits.size() <= Schema.MIN_TRAITS:
				res["reason"] = "min"
				return res
			traits.erase(id)
		if not levels.is_empty():
			levels[id] = Validator.quant(minf(float(levels.get(id, 0.0)), LEVEL_OFF))
	res["ok"] = true
	res["traits"] = traits
	res["trait_levels"] = levels
	return res


## Stav rysu pro UI: "selected" | "available" | "max" | "budget" | "conflict".
static func trait_state(traits: Array, id: String) -> String:
	if traits.has(id):
		return "selected"
	if traits.size() >= Schema.MAX_TRAITS:
		return "max"
	if Traits.conflicts_with(id, traits):
		return "conflict"
	if Schema.trait_cost(traits + [id]) > Schema.TRAIT_BUDGET:
		return "budget"
	return "available"


## Přepnutí položky v množině s limitem (aspirace, minulé práce, traumata). Vrací {ok, reason, list}.
static func toggle_in_set(list, id: String, on: bool, catalog: Dictionary, max_n: int) -> Dictionary:
	var out: Array = []
	if typeof(list) == TYPE_ARRAY:
		for x in list:
			if typeof(x) == TYPE_STRING and catalog.has(x) and not out.has(x):
				out.append(x)
	if not catalog.has(id):
		return {"ok": false, "reason": "unknown", "list": out}
	if on and not out.has(id):
		if out.size() >= max_n:
			return {"ok": false, "reason": "max", "list": out}
		out.append(id)
	elif not on:
		out.erase(id)
	return {"ok": true, "reason": "", "list": out}


## Sloučí změny do konceptu – výhradně pole z ALLOWED, deep copy. Vrací false, když nic platného nebylo.
static func apply_changes(draft: Dictionary, changes: Dictionary) -> bool:
	var any := false
	for g in changes:
		if not ALLOWED.has(g) or typeof(changes[g]) != TYPE_DICTIONARY:
			continue
		if typeof(draft.get(g)) != TYPE_DICTIONARY:
			draft[g] = {}
		for k in changes[g]:
			if not (ALLOWED[g] as Array).has(k):
				continue
			var v = changes[g][k]
			draft[g][k] = v.duplicate(true) if typeof(v) == TYPE_ARRAY or typeof(v) == TYPE_DICTIONARY else v
			any = true
	return any


## Filtr textu během psaní: zahodí řídicí/bidi/neviditelné znaky, omezí řádky (12) a délku – ale NEořezává
## mezery na krajích (jinak by nešlo napsat mezeru mezi slovy). Okraje ořízne až validátor při uložení.
static func live_text(raw, max_len: int, multiline: bool) -> String:
	if typeof(raw) != TYPE_STRING:
		return ""
	var s: String = raw
	if s.length() > max_len * 4:
		s = s.substr(0, max_len * 4)
	var out := ""
	var lines := 0
	for i in s.length():
		var c := s.unicode_at(i)
		if c == 0x0A:
			if multiline and lines < 12:
				lines += 1
				out += "\n"
			continue
		if Validator.is_forbidden_char(c):
			continue
		out += String.chr(c)
		if out.length() >= max_len:
			break
	return out


static func reason_text(reason: String) -> String:
	if reason == "max":
		return "Víc výrazných rysů už nejde (nejvýš %d)." % Schema.MAX_TRAITS
	if reason == "min":
		return "Aspoň jeden výrazný rys musí zůstat."
	if reason == "budget":
		return "Na tenhle rys už nezbývají body. Uber jiný kladný rys."
	if reason.begins_with("conflict:"):
		return "Nejde dohromady s rysem „%s“." % Effects.trait_label(reason.substr(9))
	if reason == "set_max":
		return "Tady už je vybráno maximum."
	return ""


# ------------------------------------------------------------------ veřejné API

func load_data(data: Dictionary) -> void:
	_ensure_built()
	_data = {
		"personality": (data.get("personality", {}) as Dictionary).duplicate(true) if typeof(data.get("personality")) == TYPE_DICTIONARY else {},
		"story": (data.get("story", {}) as Dictionary).duplicate(true) if typeof(data.get("story")) == TYPE_DICTIONARY else {},
		"mind": {"traumas": ((data.get("mind", {}) as Dictionary).get("traumas", []) as Array).duplicate()} if typeof(data.get("mind")) == TYPE_DICTIONARY and typeof(data["mind"].get("traumas", [])) == TYPE_ARRAY else {"traumas": []},
	}
	_sync_controls()


func set_editable(on: bool) -> void:
	_ensure_built()
	_editable = on
	_sync_controls()


func mental_health_mode() -> String:
	if mental_health_override != "":
		return mental_health_override
	var gs := _settings()
	if gs != null and gs.has_method("mental_health_mode"):
		return String(gs.mental_health_mode())
	return "full"


func traumas_offered() -> bool:
	return mental_health_mode() != "off"


# ------------------------------------------------------------------ stavba UI

func _ensure_built() -> void:
	if _built:
		return
	_built = true
	add_theme_constant_override("separation", 6)
	var hosted := personality_host != null and is_instance_valid(personality_host)
	_into = personality_host if hosted else self
	_add_head("Povaha", "Výrazné rysy jsou rychlá předvolba. Jemné ladění všech rysů je v posuvnících níže" + (" (Pokročilé volby)." if hosted else "."))
	_budget = _add_hint("")
	_budget.name = "TraitBudget"
	var grid := GridContainer.new()
	grid.name = "TraitPresets"
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_into.add_child(grid)
	for id in Schema.TRAIT_COST:
		var cb := CheckBox.new()
		cb.name = "TraitPreset_" + String(id)
		var cost := Effects.trait_cost(String(id))
		cb.text = "%s · %d" % [Effects.trait_label(String(id)), cost]
		cb.tooltip_text = Effects.trait_text(String(id))
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cb.focus_mode = Control.FOCUS_ALL
		cb.toggled.connect(_on_trait_toggled.bind(String(id)))
		_explainer(cb, Effects.trait_text(String(id)))
		grid.add_child(cb)
		_trait_boxes[String(id)] = cb
	_add_sub("Aspirace (nejvýš %d)" % Schema.MAX_ASPIRATIONS)
	var agrid := GridContainer.new()
	agrid.name = "Aspirations"
	agrid.columns = 2
	agrid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_into.add_child(agrid)
	for id in Schema.ASPIRATIONS:
		var cb := CheckBox.new()
		cb.name = "Aspiration_" + String(id)
		cb.text = String(Schema.ASPIRATIONS[id])
		cb.tooltip_text = Effects.aspiration_text(String(id))
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cb.toggled.connect(_on_set_toggled.bind("personality", "aspirations", String(id), Schema.ASPIRATIONS, Schema.MAX_ASPIRATIONS))
		_explainer(cb, Effects.aspiration_text(String(id)))
		agrid.add_child(cb)
		_asp_boxes[String(id)] = cb
	if hosted:
		_explain_pers = _make_explain(_into)
		_status_pers = Label.new()
		_status_pers.name = "TraitStatus"
		_status_pers.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_status_pers.add_theme_color_override("font_color", COLOR_WARN)
		_into.add_child(_status_pers)
	_into = self
	if not hosted:
		add_child(HSeparator.new())
	_add_head("Příběh", "Odkud postava je a čím prošla. Všechno je soukromé – ostatní hráči vidí jen jméno a vzhled.")
	_family = _add_option("Family", "Rodinné zázemí v dětství", Schema.FAMILY, "family")
	_explainer(_family, Effects.family_text(""))
	_childhood = _add_option("Childhood", "Dětství", Schema.CHILDHOOD, "childhood")
	_explainer(_childhood, Effects.childhood_text(""))
	_add_sub("Minulé práce (nejvýš %d)" % Schema.MAX_PAST_WORK)
	var wgrid := GridContainer.new()
	wgrid.name = "PastWork"
	wgrid.columns = 3
	wgrid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(wgrid)
	for id in Schema.PAST_WORK:
		var cb := CheckBox.new()
		cb.name = "PastWork_" + String(id)
		cb.text = String(Schema.PAST_WORK[id])
		cb.tooltip_text = Effects.past_work_text(String(id))
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cb.toggled.connect(_on_set_toggled.bind("story", "past_work", String(id), Schema.PAST_WORK, Schema.MAX_PAST_WORK))
		_explainer(cb, Effects.past_work_text(String(id)))
		wgrid.add_child(cb)
		_work_boxes[String(id)] = cb
	_career_hint = _add_hint("")
	_career_hint.name = "CareerHint"
	var town_label := Label.new()
	town_label.text = "Rodné město (nepovinné)"
	add_child(town_label)
	_hometown = LineEdit.new()
	_hometown.name = "Hometown"
	_hometown.max_length = HOMETOWN_MAX
	_hometown.placeholder_text = "např. Most"
	_hometown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hometown.text_changed.connect(_on_hometown_changed)
	_explainer(_hometown, Effects.NOTE_STORY_ONLY)
	add_child(_hometown)
	var bs_label := Label.new()
	bs_label.text = "Krátký příběh (nepovinné)"
	add_child(bs_label)
	_backstory = TextEdit.new()
	_backstory.name = "Backstory"
	_backstory.custom_minimum_size = Vector2(0, 96)
	_backstory.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_backstory.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_backstory.placeholder_text = "Pár vět o tom, kdo to je a co má za sebou."
	# Tab má posouvat fokus (ovládání klávesnicí), ne vkládat tabulátor.
	if "tab_input_mode" in _backstory:
		_backstory.set("tab_input_mode", false)
	_backstory.text_changed.connect(_on_backstory_changed)
	_explainer(_backstory, Effects.NOTE_STORY_ONLY)
	add_child(_backstory)
	_backstory_count = _add_hint("")
	_backstory_count.name = "BackstoryCounter"
	add_child(HSeparator.new())
	_add_head("Těžké zkušenosti", "")
	_trauma_off = _add_hint(Effects.TRAUMA_OFF)
	_trauma_off.name = "TraumaOff"
	_trauma_toggle = Button.new()
	_trauma_toggle.name = "TraumaToggle"
	_trauma_toggle.toggle_mode = true
	_trauma_toggle.focus_mode = Control.FOCUS_ALL
	_trauma_toggle.toggled.connect(_on_trauma_toggle)
	add_child(_trauma_toggle)
	_trauma_box = VBoxContainer.new()
	_trauma_box.name = "TraumaSection"
	add_child(_trauma_box)
	var intro := Label.new()
	intro.text = Effects.TRAUMA_INTRO
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.add_theme_color_override("font_color", COLOR_HINT)
	_trauma_box.add_child(intro)
	for id in Schema.TRAUMAS:
		var cb := CheckBox.new()
		cb.name = "Trauma_" + String(id)
		cb.text = String(Schema.TRAUMAS[id]["label"])
		cb.tooltip_text = Effects.trauma_text(String(id))
		cb.toggled.connect(_on_set_toggled.bind("mind", "traumas", String(id), Schema.TRAUMAS, Schema.MAX_TRAUMAS))
		_explainer(cb, Effects.trauma_text(String(id)))
		_trauma_box.add_child(cb)
		_trauma_boxes[String(id)] = cb
	add_child(HSeparator.new())
	var exp_head := Label.new()
	exp_head.text = "Co to dělá"
	exp_head.add_theme_color_override("font_color", COLOR_HEAD)
	add_child(exp_head)
	_explain = Label.new()
	_explain.name = "Explain"
	_explain.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_explain.text = "Vyber volbu (myší nebo klávesou Tab) a tady uvidíš, co dělá ve hře."
	_explain.add_theme_color_override("font_color", COLOR_HINT)
	add_child(_explain)
	_status = Label.new()
	_status.name = "StoryStatus"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_color_override("font_color", COLOR_WARN)
	add_child(_status)


func _add_head(text: String, sub: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 18)
	l.add_theme_color_override("font_color", COLOR_HEAD)
	_into.add_child(l)
	if sub != "":
		_add_hint(sub)


func _add_sub(text: String) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", COLOR_HEAD)
	_into.add_child(l)


func _add_hint(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", COLOR_HINT)
	_into.add_child(l)
	return l


func _add_option(node_name: String, caption: String, catalog: Dictionary, field: String) -> OptionButton:
	var l := Label.new()
	l.text = caption
	_into.add_child(l)
	var ob := OptionButton.new()
	ob.name = node_name
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for id in catalog:
		ob.add_item(String(catalog[id]))
		ob.set_item_metadata(ob.item_count - 1, String(id))
	ob.item_selected.connect(_on_option_selected.bind(ob, field, catalog))
	add_child(ob)
	return ob


func _explainer(c: Control, text: String) -> void:
	c.focus_entered.connect(_show_explain.bind(text))
	c.mouse_entered.connect(_show_explain.bind(text))
	# Čtečky obrazovky (AccessKit v Godotu 4.5+): stejný popis dopadu jako v panelu „Co to dělá“.
	if "accessibility_description" in c:
		c.set("accessibility_description", text)


func _show_explain(text: String) -> void:
	if _explain != null:
		_explain.text = text
	if _explain_pers != null:
		_explain_pers.text = text


func _make_explain(parent: Node) -> Label:
	parent.add_child(HSeparator.new())
	var head := Label.new()
	head.text = "Co to dělá"
	head.add_theme_color_override("font_color", COLOR_HEAD)
	parent.add_child(head)
	var l := Label.new()
	l.name = "ExplainPersonality"
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.text = "Vyber rys nebo aspiraci (myší nebo klávesou Tab) a tady uvidíš, co dělá ve hře."
	l.add_theme_color_override("font_color", COLOR_HINT)
	parent.add_child(l)
	return l


func _set_status(text: String) -> void:
	if _status != null:
		_status.text = text
	if _status_pers != null:
		_status_pers.text = text


# ------------------------------------------------------------------ synchronizace

func _sync_controls() -> void:
	_syncing = true
	_sync_controls_inner()
	_syncing = false


func _sync_controls_inner() -> void:
	var pers: Dictionary = _data["personality"]
	var traits: Array = pers.get("traits", []) if typeof(pers.get("traits", [])) == TYPE_ARRAY else []
	for id in _trait_boxes:
		var cb: CheckBox = _trait_boxes[id]
		var st := trait_state(traits, id)
		cb.set_pressed_no_signal(st == "selected")
		# Nedostupné volby zůstávají vidět (víš, co existuje), jen jsou zašedlé; poslední rys nejde odebrat.
		cb.disabled = not _editable or (st != "selected" and st != "available") \
			or (st == "selected" and traits.size() <= Schema.MIN_TRAITS)
	var cost := Schema.trait_cost(traits)
	_budget.text = Effects.TRAIT_BUDGET_TEXT % [cost, Schema.TRAIT_BUDGET, traits.size(), Schema.MIN_TRAITS, Schema.MAX_TRAITS]
	_sync_set(_asp_boxes, pers.get("aspirations", []), Schema.MAX_ASPIRATIONS)
	var story: Dictionary = _data["story"]
	_select(_family, String(story.get("family", "neuvedeno")))
	_select(_childhood, String(story.get("childhood", "neuvedeno")))
	_family.disabled = not _editable
	_childhood.disabled = not _editable
	_sync_set(_work_boxes, story.get("past_work", []), Schema.MAX_PAST_WORK)
	var pw: Array = story.get("past_work", []) if typeof(story.get("past_work", [])) == TYPE_ARRAY else []
	var track := Effects.career_track_for(pw)
	_career_hint.text = ("Ve hře začne v oboru: %s (nejnižší úroveň)." % String(Effects.Career.TRACKS.get(track, {}).get("name", track))) \
		if track != "" else "Ve hře začne bez práce (žádná z vybraných prací nenavazuje na hratelný obor)."
	var town := String(story.get("hometown", ""))
	if _hometown.text != town:
		_hometown.text = town
	_hometown.editable = _editable
	var bs := String(story.get("backstory", ""))
	if _backstory.text != bs:
		_backstory.text = bs
	_backstory.editable = _editable
	_backstory_count.text = "%d / %d znaků" % [bs.length(), BACKSTORY_MAX]
	_sync_set(_trauma_boxes, _data["mind"].get("traumas", []), Schema.MAX_TRAUMAS)
	_update_gating()


func _sync_set(boxes: Dictionary, list, max_n: int) -> void:
	var arr: Array = list if typeof(list) == TYPE_ARRAY else []
	for id in boxes:
		var cb: CheckBox = boxes[id]
		var on := arr.has(id)
		cb.set_pressed_no_signal(on)
		cb.disabled = not _editable or (not on and arr.size() >= max_n)


func _select(ob: OptionButton, value: String) -> void:
	for i in ob.item_count:
		if String(ob.get_item_metadata(i)) == value:
			if ob.selected != i:
				ob.select(i)
			return


func _update_gating() -> void:
	if not _built:
		return
	var offered := traumas_offered()
	var count: int = (_data["mind"].get("traumas", []) as Array).size()
	_trauma_off.visible = not offered
	_trauma_toggle.visible = offered
	_trauma_box.visible = offered and _trauma_open
	_trauma_toggle.set_pressed_no_signal(_trauma_open)
	_trauma_toggle.disabled = false
	var muted := mental_health_mode() == "muted"
	_trauma_toggle.text = ("Skrýt těžké zkušenosti" if _trauma_open else "Zobrazit volitelné těžké zkušenosti") \
		+ (" (vybráno: %d)" % count if count > 0 else "") + (" · ztlumený režim" if muted else "")
	for id in _trauma_boxes:
		var cb: CheckBox = _trauma_boxes[id]
		if not offered:
			cb.disabled = true


func _on_setting_changed(key: String) -> void:
	if key == "mental_health":
		if not traumas_offered():
			_trauma_open = false
		_update_gating()


func _on_trauma_toggle(on: bool) -> void:
	_trauma_open = on and traumas_offered()
	_update_gating()
	if _trauma_open:
		_show_explain(Effects.NOTE_TRAUMA)


# ------------------------------------------------------------------ události

func _emit(changes: Dictionary, description: String, coalesce := "") -> void:
	apply_changes(_data, changes)
	_set_status("")
	_sync_controls()
	story_changed.emit(changes, description, coalesce)


func _on_trait_toggled(on: bool, id: String) -> void:
	if not _editable:
		_sync_controls()
		return
	var r := toggle_trait(_data["personality"], id, on)
	if not r["ok"]:
		_sync_controls()
		_set_status(reason_text(String(r["reason"])))
		return
	var ch := {"traits": r["traits"]}
	if not (r["trait_levels"] as Dictionary).is_empty():
		ch["trait_levels"] = r["trait_levels"]
	_emit({"personality": ch}, "Trait preset " + id)


func _on_set_toggled(on: bool, group: String, field: String, id: String, catalog: Dictionary, max_n: int) -> void:
	if not _editable or (group == "mind" and not traumas_offered()):
		_sync_controls()
		return
	var r := toggle_in_set(_data[group].get(field, []), id, on, catalog, max_n)
	if not r["ok"]:
		_sync_controls()
		_set_status(reason_text("set_max"))
		return
	_emit({group: {field: r["list"]}}, "Story " + field)


func _on_option_selected(index: int, ob: OptionButton, field: String, catalog: Dictionary) -> void:
	if not _editable or index < 0 or index >= ob.item_count:
		_sync_controls()
		return
	var v := String(ob.get_item_metadata(index))
	if not catalog.has(v):
		return
	_emit({"story": {field: v}}, "Story " + field)


func _on_hometown_changed(raw: String) -> void:
	if _syncing:
		return
	if not _editable:
		_sync_controls()
		return
	var clean := live_text(raw, HOMETOWN_MAX, false)
	if clean != raw:
		var col := _hometown.caret_column
		_syncing = true
		_hometown.text = clean
		_syncing = false
		_hometown.caret_column = mini(col, clean.length())
	_emit({"story": {"hometown": clean}}, "Story hometown", "story:hometown")


func _on_backstory_changed() -> void:
	if _syncing:
		return
	if not _editable:
		_sync_controls()
		return
	var raw := _backstory.text
	var clean := live_text(raw, BACKSTORY_MAX, true)
	if clean != raw:
		_syncing = true
		_backstory.text = clean
		_syncing = false
		_backstory.set_caret_line(_backstory.get_line_count() - 1)
		_backstory.set_caret_column(_backstory.get_line(_backstory.get_line_count() - 1).length())
	_emit({"story": {"backstory": clean}}, "Story backstory", "story:backstory")


func _settings() -> Node:
	var ml := Engine.get_main_loop()
	if ml is SceneTree:
		return (ml as SceneTree).root.get_node_or_null("/root/GameSettings")
	return null
