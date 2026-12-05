extends Control

signal cases_pressed
signal settings_pressed
signal service_pressed
signal continue_pressed

var _box: VBoxContainer
var _key_hint: Label
var _service: Button
var _continue: Button
var _version: Label


func _ready() -> void:
	UiWidgets.fill(self)
	var backdrop := ColorRect.new()
	backdrop.color = NoirTheme.INK
	UiWidgets.fill(backdrop)
	add_child(backdrop)
	var center := CenterContainer.new()
	UiWidgets.fill(center)
	add_child(center)
	_box = VBoxContainer.new()
	_box.custom_minimum_size = Vector2(420, 0)
	_box.add_theme_constant_override("separation", 12)
	center.add_child(_box)
	var box := _box
	var title := UiWidgets.label("Детектив", "TitleLabel")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 48)
	title.add_theme_color_override("font_color", NoirTheme.PAPER)
	var serif := NoirTheme.serif()
	if serif != null:
		title.add_theme_font_override("font", serif)
	box.add_child(title)
	var rule := CenterContainer.new()
	var line := ColorRect.new()
	line.custom_minimum_size = Vector2(160, 2)
	line.color = NoirTheme.GOLD
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rule.add_child(line)
	box.add_child(rule)
	box.add_child(_spacer(16))
	_key_hint = UiWidgets.label(UiStrings.NEED_KEY, "KeyHint")
	_key_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_key_hint.add_theme_color_override("font_color", NoirTheme.GOLD)
	box.add_child(_key_hint)
	var cases := UiWidgets.button(UiStrings.CASE_PICK, "CasePickButton")
	cases.pressed.connect(func() -> void: cases_pressed.emit())
	box.add_child(cases)
	var settings := UiWidgets.button(UiStrings.SETTINGS, "SettingsButton")
	settings.pressed.connect(func() -> void: settings_pressed.emit())
	box.add_child(settings)
	_service = UiWidgets.button(UiStrings.SERVICE, "ServiceButton")
	_service.visible = false
	_service.pressed.connect(func() -> void: service_pressed.emit())
	box.add_child(_service)
	if OS.get_name() == "Windows":
		var leave := UiWidgets.button(UiStrings.EXIT_YES, "ExitButton")
		leave.pressed.connect(func() -> void: get_tree().quit())
		box.add_child(leave)
	for child in box.get_children():
		if child is Button:
			(child as Button).custom_minimum_size = Vector2(280, 48)
	_version = UiWidgets.label("", "VersionLabel")
	_version.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_version.add_theme_color_override("font_color", NoirTheme.MUTED)
	_version.add_theme_font_size_override("font_size", 14)
	_version.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_version.offset_bottom = -16
	_version.offset_top = -40
	add_child(_version)
	refresh()


func refresh() -> void:
	var store := SettingsStore.load_current()
	if _key_hint != null:
		_key_hint.visible = store.provider != "mock" and store.api_key.strip_edges() == ""
	if _service != null:
		_service.visible = store.developer
	_sync_continue()
	if _version != null:
		_version.text = BuildInfo.version_line()


func _sync_continue() -> void:
	var show := Game.continue_available()
	if show and _continue == null:
		_continue = UiWidgets.button(UiStrings.CONTINUE, "ContinueButton")
		_continue.custom_minimum_size = Vector2(280, 48)
		_continue.pressed.connect(func() -> void: continue_pressed.emit())
		_box.add_child(_continue)
		_box.move_child(_continue, _key_hint.get_index() + 1)
	elif not show and _continue != null:
		_continue.queue_free()
		_continue = null


func _spacer(height: float) -> Control:
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, height)
	return gap
