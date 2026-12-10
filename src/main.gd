extends Control

var _screen: Control = null
var _place := "menu"
var _exit: Control
var _scale_factor := -1.0
var _case_path := ""
var _return_to_case := false
var _back_at := 0


func _ready() -> void:
	get_tree().set_auto_accept_quit(false)
	get_tree().set_quit_on_go_back(false)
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
		_route_back()
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		if OS.get_name() == "Android":
			_route_back()
		else:
			get_tree().quit()


func _route_back() -> void:
	var now := Time.get_ticks_msec()
	if now - _back_at < 80:
		return
	_back_at = now
	handle_back()


func handle_back() -> void:
	if _exit != null and _exit.visible:
		_exit.visible = false
		return
	if _screen != null and _screen.has_method("consume_back") and _screen.consume_back():
		return
	match _place:
		"settings":
			if _return_to_case:
				_show_investigation()
			else:
				show_menu()
		"service", "cases", "finale":
			show_menu()
		"briefing":
			if _return_to_case:
				_show_investigation()
			else:
				show_cases()
		"investigation":
			if _screen != null and _screen.has_method("open_menu"):
				_screen.open_menu()
		"damaged":
			show_menu()
		_:
			if _exit != null:
				_exit.visible = true


func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo and (key.keycode == KEY_ESCAPE or key.keycode == KEY_BACK):
			_route_back()
			get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo and key.keycode == KEY_F11:
			var mode := DisplayServer.window_get_mode()
			if mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			else:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
			get_viewport().set_input_as_handled()


func show_menu() -> void:
	if _place == "investigation":
		Game.cancel_turn()
		Game.save_if_dirty()
	_return_to_case = false
	_place = "menu"
	var screen := preload("res://ui/screens/main_menu.tscn").instantiate()
	_swap(screen)
	screen.cases_pressed.connect(show_cases)
	screen.settings_pressed.connect(show_settings)
	screen.service_pressed.connect(show_service)
	screen.continue_pressed.connect(_continue_last)
	screen.refresh()


func show_cases() -> void:
	if _place == "investigation":
		Game.cancel_turn()
		Game.save_if_dirty()
	_place = "cases"
	var screen := preload("res://ui/screens/case_picker.tscn").instantiate()
	screen.back_pressed.connect(show_menu)
	screen.briefing_requested.connect(show_briefing)
	screen.continue_requested.connect(_continue_path)
	screen.finale_requested.connect(show_finale)
	screen.damaged_requested.connect(show_damaged)
	_swap(screen)


func show_briefing(path: String, from_case: bool = false) -> void:
	if _place == "investigation":
		Game.cancel_turn()
		Game.save_if_dirty()
	_case_path = path
	_return_to_case = from_case
	_place = "briefing"
	var screen := preload("res://ui/screens/briefing.tscn").instantiate()
	screen.case_path = path
	screen.from_case = from_case
	if from_case:
		screen.back_pressed.connect(_show_investigation)
		screen.return_pressed.connect(_show_investigation)
	else:
		screen.back_pressed.connect(show_cases)
		screen.start_pressed.connect(_start_case)
	_swap(screen)


func show_finale(path: String) -> void:
	if _place == "investigation":
		Game.cancel_turn()
		Game.save_if_dirty()
	_case_path = path
	_place = "finale"
	var screen := preload("res://ui/screens/finale.tscn").instantiate()
	screen.case_path = path
	screen.menu_pressed.connect(show_menu)
	screen.restarted.connect(func() -> void: show_briefing(path))
	_swap(screen)


func show_damaged(path: String, reason: String, slot: int = 0) -> void:
	_case_path = path
	_place = "damaged"
	var screen := preload("res://ui/screens/damaged_save.tscn").instantiate()
	screen.case_path = path
	screen.reason = reason
	screen.snapshot_slot = slot
	screen.menu_pressed.connect(show_menu)
	screen.restarted.connect(func() -> void: show_briefing(path))
	screen.force_pressed.connect(func() -> void:
		if Game.force_load(path, slot):
			_show_investigation()
	)
	_swap(screen)


func _start_case() -> void:
	if Game.start_case(_case_path):
		_show_investigation()


func _continue_last() -> void:
	var item := Game.available_case(SettingsStore.last_case_id())
	if item.is_empty():
		show_cases()
		return
	_continue_path(str(item.get("path", "")))


func _continue_path(path: String) -> void:
	_case_path = path
	var opened := Game.open_case(path)
	if opened.get("ok"):
		_show_investigation()
		return
	show_damaged(path, str(opened.get("reason", "corrupt")))


func _show_investigation() -> void:
	_place = "investigation"
	_return_to_case = false
	var screen := preload("res://ui/screens/investigation.tscn").instantiate()
	screen.menu_pressed.connect(show_menu)
	screen.briefing_pressed.connect(func() -> void: show_briefing(_case_path, true))
	screen.settings_pressed.connect(func() -> void: _open_settings(true))
	screen.solved.connect(func() -> void:
		var path := Game.case_path if Game.case_path != "" else _case_path
		show_finale(path)
	)
	_swap(screen)


func show_settings() -> void:
	_open_settings(false)


func _open_settings(from_case: bool) -> void:
	if _place == "investigation":
		Game.cancel_turn()
		Game.save_if_dirty()
	_return_to_case = from_case
	_place = "settings"
	var screen := preload("res://ui/screens/settings.tscn").instantiate()
	if from_case:
		screen.back_pressed.connect(_show_investigation)
	else:
		screen.back_pressed.connect(show_menu)
	screen.saved.connect(_apply_theme)
	_swap(screen)


func show_service() -> void:
	_place = "service"
	var screen := preload("res://ui/screens/service.tscn").instantiate()
	screen.back_pressed.connect(show_menu)
	screen.damaged_requested.connect(show_damaged)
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
