extends Control

var _screen: Control = null
var _place := "menu"
var _exit: Control
var _scale_factor := -1.0


func _ready() -> void:
	UiWidgets.fill(self)
	if OS.get_name() == "Windows":
		DisplayServer.window_set_min_size(Vector2i(1024, 640))
	get_window().size_changed.connect(_apply_content_scale)
	_apply_content_scale()
	_apply_theme()
	_build_exit()
	show_menu()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		handle_back()


func handle_back() -> void:
	if _exit != null and _exit.visible:
		_exit.visible = false
		return
	if _screen != null and _screen.has_method("consume_back") and _screen.consume_back():
		return
	match _place:
		"settings", "service", "cases":
			show_menu()
		"briefing":
			show_cases()
		_:
			if _exit != null:
				_exit.visible = true


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo and key.keycode == KEY_ESCAPE:
			handle_back()
			get_viewport().set_input_as_handled()
			return
		if key.pressed and not key.echo and key.keycode == KEY_F11:
			var mode := DisplayServer.window_get_mode()
			if mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			else:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
			get_viewport().set_input_as_handled()


func show_menu() -> void:
	_place = "menu"
	var screen := preload("res://ui/screens/main_menu.tscn").instantiate()
	_swap(screen)
	screen.cases_pressed.connect(show_cases)
	screen.settings_pressed.connect(show_settings)
	screen.service_pressed.connect(show_service)
	screen.refresh()


func show_cases() -> void:
	_place = "cases"
	var screen := preload("res://ui/screens/case_picker.tscn").instantiate()
	screen.back_pressed.connect(show_menu)
	screen.case_chosen.connect(show_briefing)
	_swap(screen)


func show_briefing(path: String) -> void:
	_place = "briefing"
	var screen := preload("res://ui/screens/briefing.tscn").instantiate()
	screen.case_path = path
	screen.back_pressed.connect(show_cases)
	_swap(screen)


func show_settings() -> void:
	_place = "settings"
	var screen := preload("res://ui/screens/settings.tscn").instantiate()
	screen.back_pressed.connect(show_menu)
	screen.saved.connect(_apply_theme)
	_swap(screen)


func show_service() -> void:
	_place = "service"
	var screen := preload("res://ui/screens/service.tscn").instantiate()
	screen.back_pressed.connect(show_menu)
	_swap(screen)


func _apply_content_scale() -> void:
	var window := get_window()
	var factor := UiLayout.content_scale_factor_for(Vector2(window.size))
	if is_equal_approx(factor, _scale_factor):
		return
	_scale_factor = factor
	window.content_scale_factor = factor


func _apply_theme() -> void:
	theme = NoirTheme.make(SettingsStore.load_current().text_scale)


func _build_exit() -> void:
	_exit = PanelContainer.new()
	_exit.name = "ExitConfirm"
	_exit.visible = false
	_exit.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_exit.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_exit)
	var center := CenterContainer.new()
	UiWidgets.fill(center)
	_exit.add_child(center)
	var box := VBoxContainer.new()
	center.add_child(box)
	box.add_child(UiWidgets.label(UiStrings.EXIT_TITLE, "ExitTitle"))
	var yes := UiWidgets.button(UiStrings.EXIT_YES, "ExitYes")
	yes.pressed.connect(func() -> void: get_tree().quit())
	box.add_child(yes)
	var no := UiWidgets.button(UiStrings.EXIT_NO, "ExitNo")
	no.pressed.connect(func() -> void: _exit.visible = false)
	box.add_child(no)


func _swap(screen: Control) -> void:
	Speaker.stop_and_clear(false)
	if _screen != null and is_instance_valid(_screen):
		_screen.queue_free()
	_screen = screen
	UiWidgets.fill(screen)
	add_child(screen)
	move_child(_exit, get_child_count() - 1)
