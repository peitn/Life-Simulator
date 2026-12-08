extends VBoxContainer
## Read-only presentation of a draft. Own world, visual instance, materials and rig.
## No SimAgent, game clock, private state or multiplayer calls belong here.
const Visual := preload("res://scripts/sim/sim_visual.gd")
const CharacterData := preload("res://scripts/character/character_data.gd")
const Stage := preload("res://scripts/ui/preview_stage.gd")

var viewport: SubViewport
var visual: Node3D
var camera: Camera3D
var _image: TextureRect
var _snapshot: Dictionary = {}
var _angle := 0.0
var _height := 1.8
var _model_note: Label
var _hand_pose_picker: OptionButton
var _hand_closeup := false
var _detail_view := "body"
var _hand_detail_button: Button
var _anatomy_picker: OptionButton
var _finger_controls: VBoxContainer
var _finger_sliders: Dictionary = {}
var _finger_joint_container: VBoxContainer
var _finger_joint_sliders: Dictionary = {}
# C6b – scéna náhledu (jen prezentace klienta, nikdy nemění koncept)
var _environment: Environment
var _key_light: DirectionalLight3D
var _lamp: OmniLight3D
var _light_id := "studio"
var _pose_id := "still"
var _zoom := 0.0
var _light_picker: OptionButton
var _pose_picker: OptionButton
var _zoom_slider: HSlider
var _yaw_slider: HSlider
var _dragging := false
var _loading_shown := false
var _stage_toggle: Button
var _stage_flow: HFlowContainer
var _stage_user_choice := false
# C6c: ruce, prsty a anatomie ve sbalitelné sekci (na úzkém okně se samy sbalí jako ovládání scény).
var _detail_toggle: Button
var _detail_tools: VBoxContainer
var _detail_user_choice := false
## Pod touto šířkou (px, po škálování UI) se ovládání scény samo sbalí.
const STAGE_COLLAPSE_WIDTH := 520.0
## Diagnostika rozpočtu: trvání posledního show_draft → apply_look (µs) a změněné skupiny.
var last_apply_usec := 0
var last_apply_groups: Array = []

func _ready() -> void:
    name = "CharacterPreview"
    size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _image = TextureRect.new()
    _image.custom_minimum_size = Vector2(0, 220)
    _image.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
    _image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
    # Tažení myší otáčí postavou, kolečko přibližuje (stejné jako posuvníky níže).
    _image.mouse_filter = Control.MOUSE_FILTER_STOP
    _image.name = "PreviewImage"
    _image.tooltip_text = "Táhni pro otočení, kolečkem přibliž. Totéž umí posuvníky pod náhledem."
    _image.gui_input.connect(_on_image_input)
    add_child(_image)
    viewport = SubViewport.new()
    viewport.name = "DraftWorld"
    viewport.size = Vector2i(360, 280)
    viewport.own_world_3d = true
    viewport.world_3d = World3D.new()
    viewport.handle_input_locally = false
    viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
    add_child(viewport)
    _image.texture = viewport.get_texture()
    var world_environment := WorldEnvironment.new()
    var environment := Environment.new()
    environment.background_mode = Environment.BG_COLOR
    environment.background_color = Color(0.075, 0.09, 0.12)
    environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
    environment.ambient_light_color = Color(0.8, 0.85, 1.0)
    environment.ambient_light_energy = 0.65
    world_environment.environment = environment
    viewport.add_child(world_environment)
    _environment = environment
    var light := DirectionalLight3D.new()
    light.name = "KeyLight"
    light.rotation_degrees = Vector3(-35, -25, 0)
    light.light_energy = 1.5
    viewport.add_child(light)
    _key_light = light
    _lamp = OmniLight3D.new()
    _lamp.name = "PracticalLamp"
    _lamp.visible = false
    _lamp.shadow_enabled = false
    viewport.add_child(_lamp)
    visual = Visual.new()
    visual.name = "DraftVisual"
    visual.expressions_enabled = false
    viewport.add_child(visual)
    visual.process_mode = Node.PROCESS_MODE_DISABLED
    # SimVisual's gameplay overlays are deliberately absent in a dressing preview.
    visual.get("_gem").hide()
    visual.get("_label").hide()
    camera = Camera3D.new()
    camera.projection = Camera3D.PROJECTION_ORTHOGONAL
    camera.current = true
    viewport.add_child(camera)
    _frame_character()
    var buttons := HBoxContainer.new()
    buttons.alignment = BoxContainer.ALIGNMENT_CENTER
    add_child(buttons)
    for entry in [["Vlevo", -PI / 4], ["Zepředu", 0.0], ["Vpravo", PI / 4]]:
        var button := Button.new()
        button.text = entry[0]
        button.pressed.connect(_turn.bind(float(entry[1])))
        buttons.add_child(button)
    _build_stage_controls()
    var detail_row := HBoxContainer.new()
    detail_row.name = "DetailCameraRow"
    add_child(detail_row)
    var detail_label := Label.new()
    detail_label.text = "Záběr:"
    detail_row.add_child(detail_label)
    var detail_picker := OptionButton.new()
    detail_picker.name = "DetailCameraPicker"
    detail_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    for entry in [["Celá postava","body"],["Obličej zblízka","face"],["Profil obličeje","profile"],["Ruce a nehty","hands"],["Chodidla a kotníky","feet"]]:
        detail_picker.add_item(entry[0])
        detail_picker.set_item_metadata(detail_picker.item_count-1,entry[1])
    detail_picker.item_selected.connect(func(i:int):
        _detail_view=String(detail_picker.get_item_metadata(i))
        _hand_closeup=_detail_view=="hands"
        _set_yaw(PI/2.0 if _detail_view=="profile" else 0.0)
        if _zoom_slider!=null:
            _zoom_slider.editable=_detail_view=="body"
        _frame_character())
    detail_row.add_child(detail_picker)
    _detail_toggle = Button.new()
    _detail_toggle.name = "DetailToolsToggle"
    _detail_toggle.toggle_mode = true
    _detail_toggle.button_pressed = false
    _detail_toggle.tooltip_text = "Gesta rukou, jednotlivé prsty a anatomické vrstvy. Na úzkém okně se sbalí."
    _detail_toggle.toggled.connect(func(on: bool):
        _detail_user_choice = true
        _set_detail_expanded(on))
    add_child(_detail_toggle)
    _detail_tools = VBoxContainer.new()
    _detail_tools.name = "DetailTools"
    add_child(_detail_tools)
    # Výchozí sbaleno: ruce/prsty/anatomie jsou pokročilé nástroje; editor se tak vejde i na 1280×900.
    _set_detail_expanded(false)
    var gesture_row := HBoxContainer.new()
    gesture_row.name = "AnatomyGestureRow"
    _detail_tools.add_child(gesture_row)
    var pose_label := Label.new()
    pose_label.text = "Ruce:"
    gesture_row.add_child(pose_label)
    _hand_pose_picker = OptionButton.new()
    _hand_pose_picker.name = "HandPosePreview"
    _hand_pose_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    for entry in [["Uvolněné","relaxed"],["Otevřené","open"],
        ["Pěst","fist"],["Ukázání","point"],["Špetka","pinch"]]:
        _hand_pose_picker.add_item(String(entry[0]))
        _hand_pose_picker.set_item_metadata(_hand_pose_picker.item_count-1,entry[1])
    _hand_pose_picker.select(0)
    _hand_pose_picker.item_selected.connect(_set_hand_pose_preview)
    gesture_row.add_child(_hand_pose_picker)
    _hand_detail_button = Button.new()
    _hand_detail_button.text = "Detail ruky"
    _hand_detail_button.pressed.connect(_toggle_hand_detail)
    gesture_row.add_child(_hand_detail_button)
    var digits_toggle := Button.new()
    digits_toggle.name = "IndividualFingerControlsButton"
    digits_toggle.text = "Prsty: jednotlivě"
    digits_toggle.pressed.connect(_toggle_finger_controls)
    _detail_tools.add_child(digits_toggle)
    _finger_controls = VBoxContainer.new()
    _finger_controls.name = "IndividualFingerControls"
    _finger_controls.visible = false
    _detail_tools.add_child(_finger_controls)
    var names := ["Ukazováček", "Prostředníček", "Prsteníček", "Malíček", "Palec"]
    for side in ["l", "r"]:
        for digit in 5:
            var row := HBoxContainer.new()
            _finger_controls.add_child(row)
            var label := Label.new()
            label.custom_minimum_size = Vector2(145,0)
            label.text = ("L " if side == "l" else "P ") + String(names[digit])
            row.add_child(label)
            var slider := HSlider.new()
            slider.name = "Digit_" + side + "_" + str(digit)
            slider.min_value = 0.0
            slider.max_value = 1.0
            slider.step = 0.01
            slider.value = 0.0
            slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
            slider.value_changed.connect(_on_individual_finger_changed.bind(side,digit))
            row.add_child(slider)
            _finger_sliders[side+"_"+str(digit)] = slider
    var joint_button := Button.new()
    joint_button.name = "FingerJointDetailsButton"
    joint_button.text = "Klouby prstů: základní / střední"
    joint_button.tooltip_text = "Samostatné vizuální ohyby dvou oblastí každého prstu. Není to fyzikální kostra."
    joint_button.pressed.connect(_toggle_finger_joint_controls)
    _finger_controls.add_child(joint_button)
    _finger_joint_container = VBoxContainer.new()
    _finger_joint_container.name = "IndividualFingerJointControls"
    _finger_joint_container.visible = false
    _finger_controls.add_child(_finger_joint_container)
    var skeletal_button := Button.new()
    skeletal_button.name = "ActualFingerSkeletonButton"
    skeletal_button.text = "Kostra článků prstů: vypnuto"
    skeletal_button.tooltip_text = "Skutečná samostatně otáčená 28kostní 3D podkostra, pouze v náhledu."
    skeletal_button.pressed.connect(_toggle_real_finger_skeleton)
    _finger_controls.add_child(skeletal_button)
    for side in ["l","r"]:
        for digit in 5:
            for joint in ["proximal","distal"]:
                var row := HBoxContainer.new()
                _finger_joint_container.add_child(row)
                var label := Label.new()
                label.custom_minimum_size = Vector2(160,0)
                label.text = (("L " if side=="l" else "P ") +
                    String(names[digit]) + (": základ" if joint=="proximal" else ": střed"))
                row.add_child(label)
                var slider := HSlider.new()
                slider.name = "Joint_"+side+"_"+str(digit)+"_"+joint
                slider.min_value = 0.0
                slider.max_value = 1.0
                slider.step = 0.01
                slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
                slider.value_changed.connect(_on_finger_joint_changed.bind(side,digit,joint))
                row.add_child(slider)
                _finger_joint_sliders[side+"_"+str(digit)+"_"+joint] = slider
    var anatomy_row := HBoxContainer.new()
    anatomy_row.name = "AnatomyLayerRow"
    _detail_tools.add_child(anatomy_row)
    var anatomy_label := Label.new()
    anatomy_label.text = "Anatomie:"
    anatomy_row.add_child(anatomy_label)
    _anatomy_picker = OptionButton.new()
    _anatomy_picker.name = "AnatomyViewPicker"
    _anatomy_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    for choice in [["Běžná postava","off"],["Kostra","bones"],
        ["Svaly","muscles"],["Chrupavky","cartilage"],["Tuk","fat"],
        ["Všechny vrstvy","all"]]:
        _anatomy_picker.add_item(String(choice[0]))
        _anatomy_picker.set_item_metadata(_anatomy_picker.item_count-1,choice[1])
    _anatomy_picker.select(0)
    _anatomy_picker.disabled = not visual.anatomy_available()
    _anatomy_picker.item_selected.connect(_on_anatomy_view_picked)
    anatomy_row.add_child(_anatomy_picker)
    _model_note = Label.new()
    _model_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    _model_note.text = "Náhled návrhu" if visual.uses_model() else "Náhled návrhu — zjednodušený model (assety nedostupné)"
    add_child(_model_note)

func show_draft(data: Dictionary) -> void:
    var cd := CharacterData.new()
    cd.set_from_dict(data)
    var snapshot := cd.public_snapshot()
    if snapshot == _snapshot:
        last_apply_groups = []
        last_apply_usec = 0
        return
    last_apply_groups = Stage.changed_groups(_snapshot, snapshot)
    _snapshot = snapshot.duplicate(true)
    var started := Time.get_ticks_usec()
    visual.apply_look(snapshot)
    last_apply_usec = Time.get_ticks_usec() - started
    _apply_pose()
    _update_loading_note()
    _height = float(snapshot.get("body", {}).get("height_cm", 180.0)) / 100.0
    _frame_character()

func _frame_character() -> void:
    if _zoom_slider != null:
        _zoom_slider.editable = _detail_view == "body" and not _hand_closeup
    if _detail_view in ["face","profile"] and not _hand_closeup:
        var ratio:float=_height/1.78
        camera.size=.36*ratio
        camera.position=Vector3(0,1.66*ratio,2)
        camera.look_at(Vector3(0,1.66*ratio,0))
    elif _detail_view=="feet" and not _hand_closeup:
        camera.size=.44
        camera.position=Vector3(0,.22,1.6)
        camera.look_at(Vector3(0,.12,.04))
    elif _hand_closeup:
        camera.size = .33
        camera.position = Vector3(.31, .83, 2.0)
        camera.look_at(Vector3(.31, .83, 0))
    else:
        var framing: Dictionary = Stage.zoom_framing(_height, _zoom)
        camera.size = float(framing["size"])
        camera.position = Vector3(0, float(framing["y"]), 4)
        camera.look_at(Vector3(0, float(framing["y"]), 0))

func _turn(delta: float) -> void:
    _set_yaw(0.0 if is_zero_approx(delta) else wrapf(_angle + delta, -PI, PI))

func public_snapshot() -> Dictionary:
    return _snapshot.duplicate(true)
## These gestures belong exclusively to the 3D preview and never modify
## CharacterData, the local draft, a save, or an ENet Apply transaction.
func _set_hand_pose_preview(index: int) -> void:
    if _hand_pose_picker == null or visual == null:
        return
    if index < 0 or index >= _hand_pose_picker.item_count:
        return
    var pose: String = str(_hand_pose_picker.get_item_metadata(index))
    if visual.set_hand_pose(pose):
        var positions := {
            "open":[0.0,0.0,0.0,0.0,0.0],
            "relaxed":[0.14,0.22,0.25,0.28,0.14],
            "fist":[1.0,1.0,1.0,1.0,0.84],
            "point":[0.0,0.98,0.98,0.98,0.48],
            "pinch":[0.68,0.30,0.25,0.28,0.75]
        }
        for side in ["l","r"]:
            for digit in 5:
                var widget: HSlider = _finger_sliders.get(side+"_"+str(digit))
                if widget != null:
                    widget.set_value_no_signal(float(positions[pose][digit]))
                for joint in ["proximal","distal"]:
                    var jc:HSlider=_finger_joint_sliders.get(side+"_"+str(digit)+"_"+joint)
                    if jc!=null:
                        jc.set_value_no_signal(0.0)


func _toggle_real_finger_skeleton() -> void:
    if visual == null:
        return
    var enabled:bool=not visual.finger_skeletal_view()
    if visual.set_finger_skeletal_view(enabled):
        var button:Button=get_node_or_null(
            "IndividualFingerControls/ActualFingerSkeletonButton")
        if button!=null:
            button.text=("Kostra článků prstů: zapnuto" if enabled
                else "Kostra článků prstů: vypnuto")


func _toggle_finger_joint_controls() -> void:
    if _finger_joint_container==null:
        return
    _finger_joint_container.visible=not _finger_joint_container.visible


func _toggle_finger_controls() -> void:
    if _finger_controls == null:
        return
    _finger_controls.visible = not _finger_controls.visible
    if _finger_controls.visible and not _hand_closeup:
        _toggle_hand_detail()


func _on_individual_finger_changed(value: float, side: String, digit: int) -> void:
    if visual == null or not is_finite(value):
        return
    if visual.set_finger_curl(side,digit,clampf(value,0.0,1.0)):
        # Legacy whole-digit gesture and paired joint morphs are exclusive.
        for joint in ["proximal","distal"]:
            var slider:HSlider=_finger_joint_sliders.get(side+"_"+str(digit)+"_"+joint)
            if slider!=null:
                slider.set_value_no_signal(0.0)


func _on_finger_joint_changed(value:float,side:String,digit:int,joint:String) -> void:
    if visual==null or not is_finite(value):
        return
    if visual.set_finger_joint_bend(side,digit,joint,clampf(value,0.0,1.0)):
        # Same digit's combined channel was zeroed. Other fingers untouched.
        var slider:HSlider=_finger_sliders.get(side+"_"+str(digit))
        if slider!=null:slider.set_value_no_signal(0.0)


## A client-local educational cutaway: changing this selector never updates
## character drafts, saves, simulation state or any multiplayer RPC.
func _on_anatomy_view_picked(index: int) -> void:
    if visual == null or _anatomy_picker == null:
        return
    if index < 0 or index >= _anatomy_picker.item_count:
        return
    var layer: String = str(_anatomy_picker.get_item_metadata(index))
    if not visual.set_anatomy_view(layer):
        _anatomy_picker.select(0)
        return
    if _model_note != null:
        _model_note.text = ("Náhled návrhu" if layer == "off" else
            "Anatomický řez — modelována jsou polohová data z Blenderu; " +
            "jednotlivé tkáně jsou pouze vizuální aproximace.")

func _toggle_hand_detail() -> void:
    _hand_closeup = not _hand_closeup
    _hand_detail_button.text = "Celá postava" if _hand_closeup else "Detail ruky"
    _frame_character()


# ======================================================================================
# C6b – scéna náhledu: světla, pózy, přiblížení, otáčení (29. 11. 2026)
# Vše je lokální prezentace. Koncept, CharacterData, uložení ani síť se nikdy nemění.
# ======================================================================================

func _build_stage_controls() -> void:
    # Kompaktně: čtyři buňky (popisek + prvek) v plynulém toku – na šířce 2 řádky, na úzkém okně se zalomí.
    _stage_toggle = Button.new()
    _stage_toggle.name = "StageControlsToggle"
    _stage_toggle.toggle_mode = true
    _stage_toggle.button_pressed = true
    _stage_toggle.text = "Světlo, póza a přiblížení ▾"
    _stage_toggle.tooltip_text = "Na úzkém okně se ovládání scény sbalí, aby náhled nezabral celou výšku."
    _stage_toggle.toggled.connect(func(on: bool):
        _stage_user_choice = true
        _set_stage_expanded(on))
    add_child(_stage_toggle)
    var flow := HFlowContainer.new()
    flow.name = "StageControls"
    add_child(flow)
    _stage_flow = flow
    resized.connect(_on_preview_resized)
    var cells := []
    for i in 4:
        var cell := HBoxContainer.new()
        cell.custom_minimum_size = Vector2(150, 0)
        cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
        flow.add_child(cell)
        cells.append(cell)
    var grid: HBoxContainer = cells[0]
    var light_label := Label.new()
    light_label.text = "Světlo:"
    grid.add_child(light_label)
    _light_picker = OptionButton.new()
    _light_picker.name = "LightPresetPicker"
    _light_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _light_picker.clip_text = true
    _light_picker.custom_minimum_size = Vector2(90, 0)
    _light_picker.tooltip_text = "Jak postava vypadá ve dne, v noci a v interiéru. Mění jen náhled."
    for id in Stage.LIGHT_IDS:
        _light_picker.add_item(String(Stage.LIGHT_LABELS[id]))
        _light_picker.set_item_metadata(_light_picker.item_count - 1, id)
    _light_picker.select(0)
    _light_picker.item_selected.connect(func(i: int): set_light_preset(String(_light_picker.get_item_metadata(i))))
    grid.add_child(_light_picker)
    grid = cells[1]
    var pose_label := Label.new()
    pose_label.text = "Póza:"
    grid.add_child(pose_label)
    _pose_picker = OptionButton.new()
    _pose_picker.name = "PosePicker"
    _pose_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _pose_picker.clip_text = true
    _pose_picker.custom_minimum_size = Vector2(90, 0)
    _pose_picker.tooltip_text = "Póza nebo pohyb v náhledu. Mění jen náhled."
    for id in Stage.POSE_IDS:
        _pose_picker.add_item(String(Stage.POSES[id]["label"]))
        _pose_picker.set_item_metadata(_pose_picker.item_count - 1, id)
    _pose_picker.select(0)
    _pose_picker.item_selected.connect(func(i: int): set_pose(String(_pose_picker.get_item_metadata(i))))
    grid.add_child(_pose_picker)
    grid = cells[2]
    var zoom_label := Label.new()
    zoom_label.text = "Zoom:"
    zoom_label.tooltip_text = "Přiblížení"
    grid.add_child(zoom_label)
    _zoom_slider = HSlider.new()
    _zoom_slider.name = "ZoomSlider"
    _zoom_slider.min_value = Stage.ZOOM_MIN
    _zoom_slider.max_value = Stage.ZOOM_MAX
    _zoom_slider.step = 0.01
    _zoom_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _zoom_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    _zoom_slider.custom_minimum_size = Vector2(80, 0)
    _zoom_slider.tooltip_text = "Od celé postavy (vlevo) po obličej (vpravo)."
    _zoom_slider.value_changed.connect(set_zoom)
    grid.add_child(_zoom_slider)
    grid = cells[3]
    var yaw_label := Label.new()
    yaw_label.text = "Otočení:"
    grid.add_child(yaw_label)
    _yaw_slider = HSlider.new()
    _yaw_slider.name = "YawSlider"
    _yaw_slider.min_value = -180.0
    _yaw_slider.max_value = 180.0
    _yaw_slider.step = 1.0
    _yaw_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    _yaw_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
    _yaw_slider.custom_minimum_size = Vector2(80, 0)
    _yaw_slider.tooltip_text = "Otočení postavy ve stupních."
    _yaw_slider.value_changed.connect(func(deg: float): set_yaw_degrees(deg))
    grid.add_child(_yaw_slider)
    for pair in [[_light_picker, "Světlo náhledu"], [_pose_picker, "Póza náhledu"],
            [_zoom_slider, "Přiblížení náhledu"], [_yaw_slider, "Otočení náhledu"]]:
        if "accessibility_name" in pair[0]:
            pair[0].set("accessibility_name", pair[1])


func set_light_preset(id: String) -> bool:
    if not Stage.valid_light(id):
        return false
    _light_id = id
    var p: Dictionary = Stage.light(id)
    if _environment != null:
        _environment.background_color = p["bg"]
        _environment.ambient_light_color = p["ambient"]
        _environment.ambient_light_energy = float(p["ambient_energy"])
        _environment.tonemap_mode = int(p["tonemap"])
        _environment.tonemap_exposure = float(p["exposure"])
    if _key_light != null:
        _key_light.rotation_degrees = p["key_rot"]
        _key_light.light_color = p["key_color"]
        _key_light.light_energy = float(p["key_energy"])
    if _lamp != null:
        _lamp.visible = bool(p["lamp"])
        if _lamp.visible:
            _lamp.position = p["lamp_pos"]
            _lamp.light_color = p["lamp_color"]
            _lamp.light_energy = float(p["lamp_energy"])
            _lamp.omni_range = float(p["lamp_range"])
    _sync_picker(_light_picker, id)
    return true


func light_preset() -> String:
    return _light_id


func set_pose(id: String) -> bool:
    if not Stage.valid_pose(id):
        return false
    _pose_id = id
    _sync_picker(_pose_picker, id)
    _apply_pose()
    return true


func pose() -> String:
    return _pose_id


func pose_animated() -> bool:
    return bool(Stage.pose(_pose_id)["animated"])


func set_zoom(value: float) -> void:
    _zoom = Stage.clamp_zoom(value)
    if _zoom_slider != null and not is_equal_approx(_zoom_slider.value, _zoom):
        _zoom_slider.set_value_no_signal(_zoom)
    if camera != null:
        _frame_character()


func zoom() -> float:
    return _zoom


func set_yaw_degrees(deg: float) -> void:
    if not is_finite(deg):
        return
    _set_yaw(deg_to_rad(wrapf(deg, -180.0, 180.0)))


func yaw_degrees() -> float:
    return rad_to_deg(_angle)


## Stav náhledu pro diagnostiku a testy (nikdy se neukládá do postavy).
func preview_state() -> Dictionary:
    return {"light": _light_id, "pose": _pose_id, "zoom": _zoom,
        "yaw": snappedf(rad_to_deg(_angle), 0.01), "view": _detail_view}


func _set_yaw(rad: float) -> void:
    _angle = wrapf(rad, -PI, PI) if not is_equal_approx(absf(rad), PI) else rad
    if visual != null:
        visual.rotation.y = _angle
    if _yaw_slider != null:
        _yaw_slider.set_value_no_signal(round(rad_to_deg(_angle)))


func _sync_picker(picker: OptionButton, id: String) -> void:
    if picker == null:
        return
    for i in picker.item_count:
        if String(picker.get_item_metadata(i)) == id:
            if picker.selected != i:
                picker.select(i)
            return


## Klip a rekvizita pózy. Statická póza = první snímek klidového klipu (deterministický).
func _apply_pose() -> void:
    if visual == null:
        return
    var p: Dictionary = Stage.pose(_pose_id)
    var book = visual.get("_read_book")
    if is_instance_valid(book) and book is Node3D:
        (book as Node3D).visible = p["prop"] == "book"
    var phone = visual.get("_held_phone")
    if is_instance_valid(phone) and phone is Node3D:
        (phone as Node3D).visible = p["prop"] == "phone"
    var anim = visual.get("_anim")
    if not is_instance_valid(anim) or not (anim is AnimationPlayer):
        return
    var player := anim as AnimationPlayer
    var clip := String(p["clip"])
    if not player.has_animation(clip):
        clip = "idle"
    if String(player.current_animation) != clip:
        player.play(clip)
    player.speed_scale = 1.0
    if not bool(p["animated"]):
        player.seek(0.0, true)


## Animované pózy se posouvají ručně: vizuál náhledu má záměrně vypnuté zpracování
## (žádná herní logika, LOD ani mimika), animace běží jen když je náhled vidět.
func _process(delta: float) -> void:
    if _loading_shown:
        _update_loading_note()
    if not pose_animated() or not is_visible_in_tree() or visual == null:
        return
    var anim = visual.get("_anim")
    if is_instance_valid(anim) and anim is AnimationPlayer and (anim as AnimationPlayer).is_playing():
        (anim as AnimationPlayer).advance(clampf(delta, 0.0, 0.1))


func _on_image_input(event: InputEvent) -> void:
    if event is InputEventMouseButton:
        var mb := event as InputEventMouseButton
        if mb.button_index == MOUSE_BUTTON_LEFT:
            _dragging = mb.pressed
            accept_event()
        elif mb.pressed and _detail_view == "body" and not _hand_closeup and \
                mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
            set_zoom(_zoom + (0.08 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -0.08))
            accept_event()
    elif event is InputEventMouseMotion and _dragging:
        var mm := event as InputEventMouseMotion
        _set_yaw(_angle + mm.relative.x * 0.012)
        accept_event()


## Účes a oblečení se ve hře poprvé staví ve vlákně (HairRig.async_build, ClothingWardrobe.async_load):
## náhled zatím ukazuje zástupný tvar – řekneme to nahlas, ať to nevypadá jako chyba.
func _update_loading_note() -> void:
    if visual == null or _model_note == null:
        return
    var waiting: bool = visual.hair_waiting() or visual.wardrobe_waiting()
    if waiting == _loading_shown:
        return
    _loading_shown = waiting
    if waiting:
        _model_note.text = "Náhled návrhu — připravuji účes a oblečení…"
    elif visual.anatomy_view() == "off":
        _model_note.text = "Náhled návrhu" if visual.uses_model() else "Náhled návrhu — zjednodušený model (assety nedostupné)"


func loading() -> bool:
    return _loading_shown


## C8b: staví se ještě účes nebo oblečení ve vlákně? (Přímý stav, ne jen zobrazená hláška.)
func assets_pending() -> bool:
    return visual != null and (visual.hair_waiting() or visual.wardrobe_waiting())


func _set_stage_expanded(on: bool) -> void:
    if _stage_flow == null:
        return
    _stage_flow.visible = on
    if _stage_toggle != null:
        _stage_toggle.set_pressed_no_signal(on)
        _stage_toggle.text = "Světlo, póza a přiblížení " + ("▾" if on else "▸")


func _set_detail_expanded(on: bool) -> void:
    if _detail_tools == null:
        return
    _detail_tools.visible = on
    if _detail_toggle != null:
        _detail_toggle.set_pressed_no_signal(on)
        _detail_toggle.text = "Ruce, prsty a anatomie " + ("▾" if on else "▸")


func detail_expanded() -> bool:
    return _detail_tools != null and _detail_tools.visible


func stage_expanded() -> bool:
    return _stage_flow != null and _stage_flow.visible


## Úzké okno (mobil, 320 px, velké měřítko UI): sbalit, dokud hráč sám nerozhodne jinak.
func _on_preview_resized() -> void:
    if size.x <= 0.0:
        return
    var want := size.x >= STAGE_COLLAPSE_WIDTH
    if not _stage_user_choice and want != stage_expanded():
        _set_stage_expanded(want)
    # Detaily se automaticky jen sbalí (úzké okno), nikdy samy nerozbalí; volba hráče má přednost.
    if not _detail_user_choice and not want and detail_expanded():
        _set_detail_expanded(false)
