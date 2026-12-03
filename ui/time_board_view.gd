class_name TimeBoardView
extends Control
## Доска времени в центральной колонке. Масштаб и прокрутка живут, пока открыто расследование.

signal order_changed(ids: Array)

const GUTTER := 156.0
const HANDLE := 48.0
const HIT := 48.0
const HEADER := 48.0
const HEADER_LONG := 64.0
const PLACE_H := 36.0
const ACT_H := 32.0
const EVENT_H := 48.0
const MARK_H := 44.0
const ROW_GAP := 8.0
const LABEL_SIZE := 17
const SCALE_SIZE := 18

var _layout: Dictionary = {}
var _hide_refuted := false
var _untimed_open := true
var _fitted := true
var _zoom_ppm := 1.0
var _scroll := 0.0
var _row_scroll := 0.0
var _selected := 0
var _tabs: Array = []
var _tab_index := 0
var _canvas: Control
var _empty: Label
var _untimed_button: Button
var _untimed_scroll: ScrollContainer
var _untimed_list: VBoxContainer
var _sheet: Control
var _sheet_box: VBoxContainer
var _menu_layer: Control
var _menu_panel: PanelContainer
var _hold: Timer
var _pressed := false
var _press_pos := Vector2.ZERO
var _last_pos := Vector2.ZERO
var _press_row := -1
var _press_handle := false
var _from_touch := false
var _moved := false
var _dragging := false
var _drag_index := -1
var _drop_index := -1
var _pinching := false
var _fingers := {}
var _pinch_base := 0.0
var _pinch_ppm := 0.0
var _ignore_mouse_until := 0
var _list_cards: Array = []
var _from_list := false
var _keep_id := ""


func _ready() -> void:
	custom_minimum_size = Vector2(370, 0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_ALL
	var column := VBoxContainer.new()
	column.name = "BoardColumn"
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.mouse_filter = Control.MOUSE_FILTER_PASS
	column.add_theme_constant_override("separation", 6)
	add_child(column)
	column.add_child(_toolbar())
	_canvas = BoardCanvas.new()
	_canvas.name = "BoardCanvas"
	(_canvas as BoardCanvas).host = self
	_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.clip_contents = true
	_canvas.focus_mode = Control.FOCUS_NONE
	column.add_child(_canvas)
	_empty = Label.new()
	_empty.name = "BoardEmpty"
	_empty.text = UiStrings.BOARD_EMPTY
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty.add_theme_color_override("font_color", NoirTheme.MUTED)
	_empty.add_theme_font_size_override("font_size", LABEL_SIZE)
	_empty.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty.visible = false
	_empty.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_empty.offset_top = HEADER
	_canvas.add_child(_empty)
	_build_untimed(column)
	_build_sheet()
	_build_menu()
	_hold = Timer.new()
	_hold.one_shot = true
	_hold.wait_time = 0.45
	_hold.timeout.connect(_hold_fired)
	add_child(_hold)


func reload() -> void:
	var keep := _keep_id if _keep_id != "" else _selected_id()
	_keep_id = ""
	_layout = Game.time_board() if Game != null else {}
	_selected = _index_of(keep)
	_rebuild_tabs()
	_rebuild_untimed()
	_sync_empty()
	if _canvas != null:
		_canvas.queue_redraw()


func hides_refuted() -> bool:
	return _hide_refuted


func pixels_per_minute() -> float:
	return _ppm()


func sheet_open() -> bool:
	return (_sheet != null and _sheet.visible) or (_menu_layer != null and _menu_layer.visible)


func close_sheet() -> void:
	_from_list = false
	_list_cards = []
	if _sheet != null:
		_sheet.visible = false
	if _menu_layer != null:
		_menu_layer.visible = false


func consume_popup() -> bool:
	if _menu_layer != null and _menu_layer.visible:
		_menu_layer.visible = false
		return true
	if _sheet != null and _sheet.visible and _from_list:
		_from_list = false
		_fill_list(_list_cards)
		return true
	if _sheet != null and _sheet.visible:
		_sheet.visible = false
		return true
	return false


func zoom_in() -> void:
	_zoom_at(1.25, _gutter() + _track_width() * 0.5)


func zoom_out() -> void:
	_zoom_at(1.0 / 1.25, _gutter() + _track_width() * 0.5)


func fit_view() -> void:
	_fitted = true
	_scroll = 0.0
	_clamp_scroll()
	if _canvas != null:
		_canvas.queue_redraw()


func scroll_time_px(px: float) -> void:
	_scroll += px / maxf(_ppm(), 0.001)
	_clamp_scroll()
	if _canvas != null:
		_canvas.queue_redraw()


func move_row_id(id: String, step: int) -> void:
	var ids := _ids()
	var index := ids.find(id)
	if index < 0 or step == 0:
		return
	var dest := clampi(index + step, 0, ids.size() - 1)
	if dest == index:
		return
	_reorder(index, dest)


func handle_key(key: InputEventKey) -> bool:
	if _layout.get("rows", []).is_empty() and key.keycode != KEY_LEFT and key.keycode != KEY_RIGHT:
		if key.keycode == KEY_UP or key.keycode == KEY_DOWN or key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER:
			return true
	if key.alt_pressed and not key.ctrl_pressed and (key.keycode == KEY_UP or key.keycode == KEY_DOWN):
		var step := -1 if key.keycode == KEY_UP else 1
		move_row_id(_selected_id(), step)
		return true
	if not key.alt_pressed and not key.ctrl_pressed and (key.keycode == KEY_UP or key.keycode == KEY_DOWN):
		_select_step(-1 if key.keycode == KEY_UP else 1)
		return true
	if key.keycode == KEY_LEFT or key.keycode == KEY_RIGHT:
		scroll_time_px(-48.0 if key.keycode == KEY_LEFT else 48.0)
		return true
	if key.keycode == KEY_TAB:
		_move_tab(not key.shift_pressed)
		return true
	if key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER:
		_activate()
		return true
	return false


func paint(canvas: Control) -> void:
	var font := _font()
	var box := canvas.size
	canvas.draw_rect(Rect2(Vector2.ZERO, box), NoirTheme.INK)
	var header := _header_h()
	var geom := _rows_geom()
	_paint_grid(canvas, header, box)
	for night in _layout.get("midnights", []):
		if _layout.get("long") == true:
			continue
		var x := _x_of(int(night))
		if x < _gutter() or x > box.x:
			continue
		canvas.draw_line(Vector2(x, header), Vector2(x, box.y), NoirTheme.GOLD, 1.0)
	for item in geom:
		var y := float(item.get("y", 0)) - _row_scroll
		var height := float(item.get("h", 0))
		if y + height < header or y > box.y:
			continue
		_paint_row(canvas, font, item.get("row"), y, height, int(item.get("index", 0)))
	canvas.draw_rect(Rect2(0, 0, box.x, header), NoirTheme.PANEL)
	canvas.draw_rect(Rect2(0, header, _gutter(), maxf(box.y - header, 0)), NoirTheme.INK)
	_paint_scale(canvas, font, box.x, header)
	for item in geom:
		var y := float(item.get("y", 0)) - _row_scroll
		var height := float(item.get("h", 0))
		if y + height < header or y > box.y:
			continue
		_paint_gutter(canvas, font, item.get("row"), y, height, int(item.get("index", 0)))
	if _dragging and _drop_index >= 0 and _drop_index < geom.size():
		var line_y := float(geom[_drop_index].get("y", 0)) - _row_scroll
		canvas.draw_line(Vector2(_gutter(), line_y), Vector2(box.x, line_y), NoirTheme.GOLD, 2.0)


func canvas_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		_on_touch(event as InputEventScreenTouch)
		_canvas.accept_event()
		return
	if event is InputEventScreenDrag:
		_on_screen_drag(event as InputEventScreenDrag)
		_canvas.accept_event()
		return
	if event is InputEventMagnifyGesture:
		var magnify := event as InputEventMagnifyGesture
		_zoom_at(magnify.factor, magnify.position.x)
		_canvas.accept_event()
		return
	if event is InputEventMouseButton:
		if Time.get_ticks_msec() < _ignore_mouse_until:
			_canvas.accept_event()
			return
		_on_mouse_button(event as InputEventMouseButton)
		_canvas.accept_event()
		return
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if Time.get_ticks_msec() < _ignore_mouse_until:
			return
		if _pressed:
			_on_mouse_motion(motion)
			_canvas.accept_event()
		else:
			_hover(motion.position)


func _toolbar() -> HBoxContainer:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	var hide := CheckBox.new()
	hide.name = "HideRefuted"
	hide.text = UiStrings.HIDE_REFUTED
	hide.focus_mode = Control.FOCUS_NONE
	hide.custom_minimum_size = Vector2(0, 48)
	hide.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hide.add_theme_font_size_override("font_size", LABEL_SIZE)
	hide.toggled.connect(_on_hide)
	bar.add_child(hide)
	bar.add_child(_zoom_button(UiStrings.ZOOM_OUT, "ZoomOutButton", zoom_out))
	bar.add_child(_zoom_button(UiStrings.ZOOM_IN, "ZoomInButton", zoom_in))
	bar.add_child(_zoom_button(UiStrings.FIT_TIME, "FitButton", fit_view))
	return bar


func _zoom_button(text: String, node_name: String, handler: Callable) -> Button:
	var button := UiWidgets.button(text, node_name)
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(48, 48)
	button.pressed.connect(handler)
	return button


func _build_untimed(column: VBoxContainer) -> void:
	var box := VBoxContainer.new()
	box.name = "UntimedStrip"
	box.add_theme_constant_override("separation", 4)
	_untimed_button = UiWidgets.button(UiStrings.NO_TIME_STRIP, "UntimedToggle")
	_untimed_button.focus_mode = Control.FOCUS_NONE
	_untimed_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_untimed_button.custom_minimum_size = Vector2(0, HIT)
	_untimed_button.pressed.connect(_toggle_untimed)
	box.add_child(_untimed_button)
	_untimed_list = VBoxContainer.new()
	_untimed_list.name = "UntimedList"
	_untimed_list.add_theme_constant_override("separation", 4)
	_untimed_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_untimed_scroll = ScrollContainer.new()
	_untimed_scroll.name = "UntimedScroll"
	_untimed_scroll.custom_minimum_size = Vector2(0, 72)
	_untimed_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_untimed_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_untimed_scroll.add_child(_untimed_list)
	UiWidgets.follow_width(_untimed_scroll, _untimed_list)
	box.add_child(_untimed_scroll)
	column.add_child(box)


func _build_sheet() -> void:
	_sheet = Control.new()
	_sheet.name = "CardSheet"
	_sheet.visible = false
	_sheet.mouse_filter = Control.MOUSE_FILTER_STOP
	_sheet.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sheet.gui_input.connect(_on_sheet_input)
	add_child(_sheet)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sheet.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sheet.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(280, 0)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	panel.add_child(margin)
	_sheet_box = VBoxContainer.new()
	_sheet_box.custom_minimum_size = Vector2(280, 0)
	_sheet_box.add_theme_constant_override("separation", 8)
	margin.add_child(_sheet_box)


func _build_menu() -> void:
	_menu_layer = Control.new()
	_menu_layer.name = "RowMenu"
	_menu_layer.visible = false
	_menu_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	_menu_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu_layer.gui_input.connect(_on_menu_layer)
	add_child(_menu_layer)
	_menu_panel = PanelContainer.new()
	_menu_panel.position = Vector2(8, 48)
	_menu_panel.custom_minimum_size = Vector2(220, 0)
	_menu_layer.add_child(_menu_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	_menu_panel.add_child(box)
	box.add_child(_menu_button(UiStrings.ROW_UP, "RowUpButton", -1))
	box.add_child(_menu_button(UiStrings.ROW_DOWN, "RowDownButton", 1))
	var reset := UiWidgets.button(UiStrings.ROW_RESET, "RowResetButton")
	reset.focus_mode = Control.FOCUS_NONE
	reset.pressed.connect(func() -> void:
		_menu_layer.visible = false
		order_changed.emit([])
	)
	box.add_child(reset)


func _menu_button(text: String, node_name: String, step: int) -> Button:
	var button := UiWidgets.button(text, node_name)
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(func() -> void:
		var id := _selected_id()
		_menu_layer.visible = false
		move_row_id(id, step)
	)
	return button


func _on_hide(on: bool) -> void:
	_hide_refuted = on
	_rebuild_tabs()
	_rebuild_untimed()
	_sync_empty()
	if _canvas != null:
		_canvas.queue_redraw()


func _toggle_untimed() -> void:
	_untimed_open = not _untimed_open
	_rebuild_untimed()


func _rebuild_untimed() -> void:
	if _untimed_list == null:
		return
	for child in _untimed_list.get_children():
		child.free()
	var items: Array = []
	for item in _layout.get("untimed", []):
		if item is Dictionary and not (_hide_refuted and (item as Dictionary).get("refuted") == true):
			items.append(item)
	var host := _untimed_button.get_parent() as Control
	if host != null:
		host.visible = not items.is_empty()
	_untimed_button.text = "%s %s" % [UiStrings.NO_TIME_STRIP, "▾" if _untimed_open else "▸"]
	_untimed_scroll.visible = _untimed_open and not items.is_empty()
	var font := _font()
	for item in items:
		var card := item as Dictionary
		var line := RichTextLabel.new()
		line.bbcode_enabled = true
		line.fit_content = true
		line.scroll_active = false
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.custom_minimum_size = Vector2(0, HIT)
		line.add_theme_font_size_override("normal_font_size", LABEL_SIZE)
		line.add_theme_color_override("default_color", NoirTheme.MUTED if card.get("refuted") == true else NoirTheme.PAPER)
		var wash := StyleBoxFlat.new()
		wash.bg_color = Color(0.23, 0.23, 0.25)
		wash.set_content_margin_all(10)
		line.add_theme_stylebox_override("normal", wash)
		if font != null:
			line.add_theme_font_override("normal_font", font)
		var text := "%s\n%s: «%s»" % [UiStrings.NO_TIME_CARD, str(card.get("character", "")), str(card.get("text", ""))]
		if card.get("refuted") == true:
			line.text = "[s]%s[/s]" % _bb(text)
		else:
			line.text = _bb(text)
		_untimed_list.add_child(line)


func _sync_empty() -> void:
	if _empty == null:
		return
	var rows: Array = _layout.get("rows", []) if _layout.get("rows") is Array else []
	var untimed := false
	for item in _layout.get("untimed", []):
		if item is Dictionary and not (_hide_refuted and (item as Dictionary).get("refuted") == true):
			untimed = true
			break
	_empty.visible = rows.is_empty() and not untimed


func _on_sheet_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.pressed and mouse.button_index == MOUSE_BUTTON_LEFT:
			var panel := _sheet_box.get_parent().get_parent() as Control
			if panel != null and not panel.get_global_rect().has_point(mouse.global_position):
				close_sheet()
			_sheet.accept_event()


func _on_menu_layer(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.pressed and not _menu_panel.get_global_rect().has_point(mouse.global_position):
			_menu_layer.visible = false
		_menu_layer.accept_event()


func _open_menu(index: int) -> void:
	if index < 0:
		return
	_selected = index
	_menu_layer.visible = true
	var geom := _rows_geom()
	var y := 48.0
	if index < geom.size():
		y = float(geom[index].get("y", 0)) - _row_scroll
	var origin := _canvas.position.y + y
	_menu_panel.position = Vector2(8, clampf(origin, 0, maxf(0, size.y - 160)))
	if _canvas != null:
		_canvas.queue_redraw()


func _open_cards(cards: Array) -> void:
	if cards.size() == 1 and cards[0] is Dictionary:
		_list_cards = []
		_from_list = false
		_fill_detail(cards[0])
		_sheet.visible = true
		return
	_list_cards = cards.duplicate()
	_from_list = false
	_fill_list(cards)
	_sheet.visible = true


func _fill_list(cards: Array) -> void:
	_clear_sheet()
	var title := Label.new()
	title.text = "Несколько записей"
	title.add_theme_color_override("font_color", NoirTheme.GOLD)
	title.add_theme_font_size_override("font_size", 18)
	_sheet_box.add_child(title)
	for card in cards:
		if not (card is Dictionary):
			continue
		var body := card as Dictionary
		var caption := str(body.get("label", ""))
		if str(body.get("time_label", "")) != "":
			caption = "%s · %s" % [caption, str(body.get("time_label", ""))]
		if body.get("refuted") == true:
			caption = "%s · %s" % [caption, RulesEngine.MARK_REFUTED]
		elif body.get("vague") == true:
			caption = "%s · %s" % [caption, RulesEngine.MARK_VAGUE]
		var button := UiWidgets.button(caption, "CardPick")
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.pressed.connect(_fill_detail.bind(body))
		_sheet_box.add_child(button)


func _fill_detail(card: Dictionary) -> void:
	_from_list = not _list_cards.is_empty() and _sheet_box.get_child_count() > 0 and _sheet.visible
	if _list_cards.is_empty():
		_from_list = false
	_clear_sheet()
	var who := Label.new()
	who.name = "CardOwner"
	who.text = str(card.get("owner", ""))
	who.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	who.add_theme_color_override("font_color", NoirTheme.GOLD)
	who.add_theme_font_size_override("font_size", 18)
	_sheet_box.add_child(who)
	var when := Label.new()
	when.name = "CardTime"
	when.text = str(card.get("time_label", ""))
	when.add_theme_color_override("font_color", NoirTheme.MUTED)
	_sheet_box.add_child(when)
	var text := Label.new()
	text.name = "CardBody"
	text.text = str(card.get("body", card.get("label", "")))
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size = Vector2(280, 0)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_theme_font_size_override("font_size", LABEL_SIZE)
	_sheet_box.add_child(text)
	if card.get("refuted") == true:
		var mark := Label.new()
		mark.name = "CardRefuted"
		mark.text = RulesEngine.MARK_REFUTED
		mark.add_theme_color_override("font_color", NoirTheme.MUTED)
		_sheet_box.add_child(mark)
	elif card.get("vague") == true:
		var vague := Label.new()
		vague.name = "CardVague"
		vague.text = RulesEngine.MARK_VAGUE
		vague.add_theme_color_override("font_color", NoirTheme.MUTED)
		_sheet_box.add_child(vague)
	_sheet.visible = true


func _clear_sheet() -> void:
	if _sheet_box == null:
		return
	for child in _sheet_box.get_children():
		child.free()


func _on_mouse_button(event: InputEventMouseButton) -> void:
	if event.button_index == MOUSE_BUTTON_WHEEL_UP or event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		var down := event.button_index == MOUSE_BUTTON_WHEEL_DOWN
		if event.ctrl_pressed:
			_zoom_at(1.0 / 1.15 if down else 1.15, event.position.x)
		elif event.shift_pressed:
			scroll_time_px(48.0 if down else -48.0)
		else:
			_row_scroll += 48.0 if down else -48.0
			_clamp_row_scroll()
			_canvas.queue_redraw()
		return
	if event.button_index != MOUSE_BUTTON_LEFT:
		return
	if event.pressed:
		_begin_press(event.position, false)
	else:
		_end_press(event.position)


func _on_touch(event: InputEventScreenTouch) -> void:
	_ignore_mouse_until = Time.get_ticks_msec() + 500
	if event.pressed:
		_fingers[event.index] = event.position
		if _fingers.size() >= 2:
			_hold.stop()
			_dragging = false
			_pinching = true
			_pinch_base = _finger_span()
			_pinch_ppm = _ppm()
			return
		_begin_press(event.position, true)
		return
	_fingers.erase(event.index)
	if _fingers.size() < 2:
		_pinching = false
	if _fingers.is_empty():
		_end_press(event.position)


func _on_screen_drag(event: InputEventScreenDrag) -> void:
	_ignore_mouse_until = Time.get_ticks_msec() + 500
	_fingers[event.index] = event.position
	if _pinching and _fingers.size() >= 2:
		var span := _finger_span()
		if _pinch_base > 1.0:
			var anchor := _finger_mid().x
			var minute := _minute_at(anchor)
			_fitted = false
			_zoom_ppm = clampf(_pinch_ppm * span / _pinch_base, _fit_ppm(), _max_ppm())
			_anchor_minute(minute, anchor)
			if _canvas != null:
				_canvas.queue_redraw()
		return
	if not _pressed:
		return
	if event.position.distance_to(_press_pos) > 10.0:
		_moved = true
		if not _dragging:
			_hold.stop()
	if _dragging:
		_drag_to(event.position)
	elif _moved and not _press_handle:
		_pan_by(event.relative)


func _on_mouse_motion(event: InputEventMouseMotion) -> void:
	if event.position.distance_to(_press_pos) < 8.0:
		return
	_moved = true
	if _press_handle and not _from_touch:
		_drag_to(event.position)
	elif not _press_handle:
		_pan_by(event.position - _last_pos)
	_last_pos = event.position


func _begin_press(pos: Vector2, touch: bool) -> void:
	_pressed = true
	_press_pos = pos
	_last_pos = pos
	_moved = false
	_from_touch = touch
	_dragging = false
	_press_row = _row_index_at(pos)
	_press_handle = _gutter_kind(pos) == "handle"
	if touch and _press_handle:
		_hold.start()


func _end_press(pos: Vector2) -> void:
	_hold.stop()
	var dragged := _dragging
	var origin := _drag_index
	var dest := _drop_index
	_pressed = false
	_dragging = false
	_pinching = false
	if dragged and origin >= 0 and dest >= 0 and origin != dest:
		_reorder(origin, dest)
		return
	if _moved:
		if _canvas != null:
			_canvas.queue_redraw()
		return
	var kind := _gutter_kind(pos)
	if kind == "handle" or kind == "label":
		var index := _row_index_at(pos)
		if index >= 0:
			_selected = index
			_tab_index = _tab_of_row(index)
			_open_menu(index)
		return
	var cards := _cards_at(pos)
	if not cards.is_empty():
		_open_cards(cards)


func _hold_fired() -> void:
	if _pressed and _press_handle and not _moved and _press_row >= 0:
		_dragging = true
		_drag_index = _press_row
		_drop_index = _press_row
		if _canvas != null:
			_canvas.queue_redraw()


func _drag_to(pos: Vector2) -> void:
	_dragging = true
	if _drag_index < 0:
		_drag_index = _press_row
	_drop_index = _row_index_at(pos)
	if _drop_index < 0:
		_drop_index = _drag_index
	if _canvas != null:
		_canvas.queue_redraw()


func _pan_by(delta: Vector2) -> void:
	_scroll -= delta.x / maxf(_ppm(), 0.001)
	_row_scroll -= delta.y
	_clamp_scroll()
	_clamp_row_scroll()
	if _canvas != null:
		_canvas.queue_redraw()


func _hover(pos: Vector2) -> void:
	if _gutter_kind(pos) == "label":
		var index := _row_index_at(pos)
		var rows: Array = _layout.get("rows", []) if _layout.get("rows") is Array else []
		if index >= 0 and index < rows.size() and rows[index] is Dictionary:
			_canvas.tooltip_text = str((rows[index] as Dictionary).get("label", ""))
			return
	var cards := _cards_at(pos)
	if cards.is_empty():
		_canvas.tooltip_text = ""
		return
	var lines: PackedStringArray = PackedStringArray()
	for card in cards:
		if card is Dictionary:
			lines.append(_tip(card))
	_canvas.tooltip_text = "\n\n".join(lines)


func _tip(card: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	var owner := str(card.get("owner", ""))
	if owner != "":
		parts.append(owner)
	var body := str(card.get("body", card.get("label", "")))
	if body != "":
		parts.append(body)
	var when := str(card.get("time_label", ""))
	if when != "":
		parts.append(when)
	if card.get("refuted") == true:
		parts.append(RulesEngine.MARK_REFUTED)
	elif card.get("vague") == true:
		parts.append(RulesEngine.MARK_VAGUE)
	return "\n".join(parts)


func _zoom_at(factor: float, anchor_x: float) -> void:
	var old := _ppm()
	var minute := _minute_at(anchor_x)
	_fitted = false
	_zoom_ppm = clampf(old * factor, _fit_ppm(), _max_ppm())
	_anchor_minute(minute, anchor_x)
	if _canvas != null:
		_canvas.queue_redraw()


func _anchor_minute(minute: float, anchor_x: float) -> void:
	_scroll = minute - float(_start()) - (anchor_x - _gutter()) / maxf(_ppm(), 0.001)
	_clamp_scroll()


func _paint_scale(canvas: Control, font: Font, width: float, header: float) -> void:
	var scale := TimeBoard.ticks(_start(), _end(), _ppm(), 56.0)
	var nights: Array = scale.get("midnights", []) if scale.get("midnights") is Array else []
	if _layout.get("long") == true:
		for day in scale.get("days", []):
			if not (day is Dictionary):
				continue
			var left := _x_of(int((day as Dictionary).get("from", 0)))
			var right := _x_of(int((day as Dictionary).get("to", 0)))
			var edge := _x_of(int((day as Dictionary).get("from", 0)))
			if int((day as Dictionary).get("from", 0)) > _start() and edge >= _gutter() and edge <= width:
				canvas.draw_line(Vector2(edge, 4), Vector2(edge, header), NoirTheme.LINE, 1.0)
			left = clampf(left, _gutter(), width)
			right = clampf(right, _gutter(), width)
			if right - left < 8.0:
				continue
			var caption := UiStrings.DAY_LABEL % int((day as Dictionary).get("day", 1))
			canvas.draw_string(font, Vector2(left + 4, 16), caption, HORIZONTAL_ALIGNMENT_LEFT, right - left - 8, SCALE_SIZE, NoirTheme.MUTED)
	for mark in scale.get("marks", []):
		var minute := int(mark)
		var x := _x_of(minute)
		if x < _gutter() - 4 or x > width + 4:
			continue
		canvas.draw_line(Vector2(x, header - 18), Vector2(x, header), NoirTheme.LINE, 2.0)
		var midnight: bool = _layout.get("long") != true and nights.has(minute)
		var caption := UiStrings.MIDNIGHT if midnight else TimeBoard.clock(minute, false)
		var color := NoirTheme.GOLD if midnight else NoirTheme.PAPER
		canvas.draw_string(font, Vector2(x - 28, header - 20), caption, HORIZONTAL_ALIGNMENT_LEFT, 80, SCALE_SIZE, color)


func _paint_gutter(canvas: Control, font: Font, row: Dictionary, y: float, height: float, index: int) -> void:
	var selected := index == _selected
	if selected:
		canvas.draw_rect(Rect2(0, y, _gutter(), height), NoirTheme.BUTTON_HOVER)
		canvas.draw_rect(Rect2(0, y, 3, height), NoirTheme.GOLD)
	canvas.draw_string(font, Vector2(8, y + minf(height, HANDLE) * 0.5 + 6), "⋮⋮", HORIZONTAL_ALIGNMENT_LEFT, HANDLE, LABEL_SIZE, NoirTheme.MUTED)
	var label := str(row.get("label", ""))
	if str(row.get("kind", "")) == "evidence":
		label = "%s %s" % [UiStrings.EVIDENCE_MARK, label]
	var shown := _ellipsis(font, label, _gutter() - HANDLE - 8, LABEL_SIZE)
	canvas.draw_string(font, Vector2(HANDLE, y + minf(height, HANDLE) * 0.5 + 6), shown, HORIZONTAL_ALIGNMENT_LEFT, _gutter() - HANDLE - 6, LABEL_SIZE, NoirTheme.PAPER)


func _paint_row(canvas: Control, font: Font, row: Dictionary, y: float, height: float, index: int) -> void:
	var cursor := y + 4.0
	var tracks: Dictionary = row.get("tracks", {}) if row.get("tracks") is Dictionary else {}
	if str(row.get("kind", "")) == "evidence":
		_paint_lanes(canvas, font, _packed(tracks, "mark"), cursor, MARK_H, "mark", index)
		return
	var place := _packed(tracks, "place")
	var activity := _packed(tracks, "activity")
	var event := _packed(tracks, "event")
	if place.is_empty() and activity.is_empty() and event.is_empty():
		canvas.draw_string(font, Vector2(_gutter() + 12, y + height * 0.62), UiStrings.BOARD_ROW_EMPTY, HORIZONTAL_ALIGNMENT_LEFT, canvas.size.x - _gutter() - 20, LABEL_SIZE, NoirTheme.MUTED)
		return
	cursor = _paint_lanes(canvas, font, place, cursor, PLACE_H, "place", index)
	cursor = _paint_lanes(canvas, font, activity, cursor, ACT_H, "activity", index)
	_paint_lanes(canvas, font, event, cursor, EVENT_H, "event", index)


func _paint_lanes(canvas: Control, font: Font, packed: Array, y: float, lane_h: float, kind: String, _row_index: int) -> float:
	var cursor := y
	for lane in packed:
		if not (lane is Array) or (lane as Array).is_empty():
			continue
		if kind == "event":
			_paint_events(canvas, font, lane, cursor, lane_h)
		else:
			for card in lane:
				if card is Dictionary:
					_paint_bar(canvas, font, card, cursor, lane_h - 4.0, kind)
		cursor += lane_h
	return cursor


func _paint_bar(canvas: Control, font: Font, card: Dictionary, y: float, height: float, kind: String) -> void:
	var rect := _bar_rect(card, y, height)
	if rect.size.x < 1.0:
		return
	var refuted: bool = card.get("refuted") == true
	var color := NoirTheme.GOLD
	if kind == "activity":
		color = NoirTheme.BUTTON
	elif kind == "mark":
		color = NoirTheme.GOOD
	if refuted:
		color = NoirTheme.MUTED
	var caption := str(card.get("label", ""))
	var slot := _label_slot(card)
	if kind == "mark" and card.get("point") != true:
		canvas.draw_dashed_line(Vector2(rect.position.x, rect.position.y + height * 0.5), Vector2(rect.end.x, rect.position.y + height * 0.5), color, 2.0, 6.0)
		_paint_side_label(canvas, font, caption, rect.position.x, rect.position.y + (4.0 if slot == 0 else height - 2.0), maxf(rect.size.x, 96.0), refuted)
	elif card.get("point") == true and kind == "mark":
		var center := rect.get_center()
		_diamond(canvas, center, 9.0, color)
		var label_y := center.y - 6.0 if slot == 0 else center.y + 16.0
		_paint_side_label(canvas, font, caption, center.x + 14.0, label_y, 160.0, refuted)
	else:
		canvas.draw_rect(rect, color)
		if kind == "activity":
			canvas.draw_rect(rect, NoirTheme.LINE, false, 1.0)
		var logical := _logical_width(card)
		if logical >= 48.0 and caption != "":
			var shown := _ellipsis(font, caption, logical - 8.0, SCALE_SIZE)
			if font == null or font.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, SCALE_SIZE).x <= logical - 6.0:
				var baseline := rect.position.y + (height * 0.42 if slot == 0 else height * 0.86)
				canvas.draw_string(font, Vector2(rect.position.x + 4, baseline), shown, HORIZONTAL_ALIGNMENT_LEFT, logical - 8.0, SCALE_SIZE, NoirTheme.INK if not refuted and kind == "place" else NoirTheme.PAPER)
	if refuted:
		var mid := rect.position.y + height * 0.5
		canvas.draw_line(Vector2(rect.position.x + 2, mid), Vector2(rect.end.x - 2, mid), NoirTheme.PAPER, 1.0)
	if _focused_card(card):
		canvas.draw_rect(rect.grow(2), NoirTheme.GOLD, false, 2.0)


func _paint_events(canvas: Control, font: Font, lane: Array, y: float, height: float) -> void:
	var pins: Array = []
	for card in lane:
		if card is Dictionary and (card as Dictionary).get("fuzzy") == true:
			_paint_fuzzy(canvas, font, card, y, height)
		elif card is Dictionary:
			pins.append(card)
	if pins.is_empty():
		return
	var gap := TimeBoard.PIN_GAP_PX / maxf(_ppm(), 0.001)
	var groups := TimeBoard.clusters(pins, gap)
	for index in groups.size():
		var group: Dictionary = groups[index]
		var cards: Array = group.get("cards", [])
		var x := _x_of(int(group.get("from", 0)))
		if x < _gutter() - 8 or x > canvas.size.x + 8:
			continue
		var center := Vector2(x, y + height * 0.42)
		if group.get("circle") == true:
			canvas.draw_circle(center, 12, NoirTheme.GOLD)
			var count := str(int(group.get("count", cards.size())))
			canvas.draw_string(font, center + Vector2(-6, 5), count, HORIZONTAL_ALIGNMENT_LEFT, 24, SCALE_SIZE, NoirTheme.INK)
		else:
			var head: Dictionary = cards[0]
			canvas.draw_circle(center, 6, NoirTheme.PAPER if head.get("refuted") != true else NoirTheme.MUTED)
			var next_x := canvas.size.x
			if index + 1 < groups.size():
				next_x = _x_of(int((groups[index + 1] as Dictionary).get("from", 0)))
			var room := maxf(next_x - x - 16.0, 48.0)
			var slot := _label_slot(head)
			var baseline := center.y - 10.0 if slot == 0 else center.y + 18.0
			_paint_side_label(canvas, font, str(head.get("label", "")), x + 12.0, baseline, room, head.get("refuted") == true)
			if head.get("refuted") == true:
				canvas.draw_line(Vector2(x + 12, center.y), Vector2(minf(x + 12 + room, x + 96), center.y), NoirTheme.MUTED, 1.0)


func _paint_grid(canvas: Control, header: float, box: Vector2) -> void:
	var scale := TimeBoard.ticks(_start(), _end(), _ppm(), 72.0)
	for mark in scale.get("marks", []):
		var x := _x_of(int(mark))
		if x < _gutter() or x > box.x:
			continue
		canvas.draw_line(Vector2(x, header), Vector2(x, box.y), NoirTheme.LINE, 1.0)


func _paint_fuzzy(canvas: Control, font: Font, card: Dictionary, y: float, height: float) -> void:
	var rect := _bar_rect(card, y + 8.0, maxf(height - 16.0, 12.0))
	if rect.size.x < 1.0:
		return
	var wash := NoirTheme.GOLD
	wash.a = 0.28
	canvas.draw_rect(rect, wash)
	canvas.draw_rect(rect, NoirTheme.GOLD, false, 1.0)
	var phrase := str(card.get("time_label", card.get("label", "")))
	_paint_side_label(canvas, font, phrase, rect.position.x + 6.0, rect.position.y + rect.size.y * 0.72, maxf(rect.size.x - 8.0, 48.0), false)


func _paint_side_label(canvas: Control, font: Font, caption: String, x: float, baseline: float, room: float, struck: bool) -> void:
	if caption == "" or font == null or room < 24.0:
		return
	var shown := _ellipsis(font, caption, room, LABEL_SIZE)
	var color := NoirTheme.MUTED if struck else NoirTheme.PAPER
	canvas.draw_string(font, Vector2(x, baseline), shown, HORIZONTAL_ALIGNMENT_LEFT, room, LABEL_SIZE, color)


func _label_slot(card: Dictionary) -> int:
	if card.get("refuted") == true:
		return 1
	var id := str(card.get("id", ""))
	var total := 0
	for index in id.length():
		total += id.unicode_at(index)
	return total % 2


func _diamond(canvas: Control, center: Vector2, radius: float, color: Color) -> void:
	var points := PackedVector2Array([
		center + Vector2(0, -radius),
		center + Vector2(radius, 0),
		center + Vector2(0, radius),
		center + Vector2(-radius, 0),
	])
	canvas.draw_colored_polygon(points, color)


func _rows_geom() -> Array:
	var y := _header_h()
	var geom: Array = []
	var rows: Array = _layout.get("rows", []) if _layout.get("rows") is Array else []
	for index in rows.size():
		var row: Dictionary = rows[index]
		var height := _row_height(row)
		geom.append({"row": row, "y": y, "h": height, "index": index})
		y += height + ROW_GAP
	return geom


func _row_height(row: Dictionary) -> float:
	var tracks: Dictionary = row.get("tracks", {}) if row.get("tracks") is Dictionary else {}
	var height := 8.0
	if str(row.get("kind", "")) == "evidence":
		height += float(_packed(tracks, "mark").size()) * MARK_H
	else:
		height += float(_packed(tracks, "place").size()) * PLACE_H
		height += float(_packed(tracks, "activity").size()) * ACT_H
		height += float(_packed(tracks, "event").size()) * EVENT_H
	return maxf(height, HIT)


func _packed(tracks: Dictionary, key: String) -> Array:
	var packed: Array = tracks.get(key, []) if tracks.get(key) is Array else []
	if not _hide_refuted:
		return packed
	var kept: Array = []
	for card in TimeBoard.cards_of(packed):
		if card is Dictionary and (card as Dictionary).get("refuted") != true:
			kept.append(card)
	return TimeBoard.lanes(kept)


func _bar_rect(card: Dictionary, y: float, height: float) -> Rect2:
	var x := _x_of(int(card.get("from", 0)))
	var width := _logical_width(card)
	var right := x + width
	var left := maxf(x, _gutter())
	var edge := _canvas.size.x if _canvas != null else left + width
	var end := minf(right, edge)
	if end - left < 1.0:
		return Rect2()
	return Rect2(left, y, end - left, height)


func _logical_width(card: Dictionary) -> float:
	if card.get("point") == true:
		return TimeBoard.MIN_SPAN_PX
	var span := maxi(int(card.get("to", 0)) - int(card.get("from", 0)), 0)
	return maxf(TimeBoard.MIN_SPAN_PX, float(span) * _ppm())


func _cards_at(pos: Vector2) -> Array:
	var found: Array = []
	var seen := {}
	for item in _rows_geom():
		var row: Dictionary = item.get("row", {})
		var y := float(item.get("y", 0)) - _row_scroll
		var tracks: Dictionary = row.get("tracks", {}) if row.get("tracks") is Dictionary else {}
		var cursor := y + 4.0
		if str(row.get("kind", "")) == "evidence":
			_collect_bars(found, seen, _packed(tracks, "mark"), cursor, MARK_H, pos, "mark")
			continue
		cursor = _collect_bars(found, seen, _packed(tracks, "place"), cursor, PLACE_H, pos, "place")
		cursor = _collect_bars(found, seen, _packed(tracks, "activity"), cursor, ACT_H, pos, "activity")
		_collect_events(found, seen, _packed(tracks, "event"), cursor, EVENT_H, pos)
	return found


func _collect_bars(found: Array, seen: Dictionary, packed: Array, y: float, lane_h: float, pos: Vector2, kind: String) -> float:
	var cursor := y
	for lane in packed:
		if lane is Array:
			for card in lane:
				if card is Dictionary:
					var rect := _inflate(_bar_rect(card, cursor, lane_h - 4.0))
					if rect.size.x > 1.0 and rect.has_point(pos) and not seen.has(str((card as Dictionary).get("id", ""))):
						seen[str((card as Dictionary).get("id", ""))] = true
						found.append(card)
		cursor += lane_h
	return cursor


func _collect_events(found: Array, seen: Dictionary, packed: Array, y: float, lane_h: float, pos: Vector2) -> void:
	var cursor := y
	var gap := TimeBoard.PIN_GAP_PX / maxf(_ppm(), 0.001)
	for lane in packed:
		if not (lane is Array):
			continue
		var pins: Array = []
		for card in lane:
			if card is Dictionary and (card as Dictionary).get("fuzzy") == true:
				var band := _inflate(_bar_rect(card, cursor, lane_h - 4))
				if band.size.x > 1.0 and band.has_point(pos) and not seen.has(str((card as Dictionary).get("id", ""))):
					seen[str((card as Dictionary).get("id", ""))] = true
					found.append(card)
			elif card is Dictionary:
				pins.append(card)
		for group in TimeBoard.clusters(pins, gap):
			if not (group is Dictionary):
				continue
			var x := _x_of(int((group as Dictionary).get("from", 0)))
			var rect := _inflate(Rect2(x - 8, cursor, 16, lane_h - 4))
			if rect.has_point(pos):
				for card in (group as Dictionary).get("cards", []):
					if card is Dictionary and not seen.has(str((card as Dictionary).get("id", ""))):
						seen[str((card as Dictionary).get("id", ""))] = true
						found.append(card)
		cursor += lane_h


func _inflate(rect: Rect2) -> Rect2:
	if rect.size.x < 1.0:
		return rect
	var width := maxf(rect.size.x, HIT)
	var height := maxf(rect.size.y, HIT)
	return Rect2(rect.get_center() - Vector2(width, height) * 0.5, Vector2(width, height))


func _row_index_at(pos: Vector2) -> int:
	for item in _rows_geom():
		var y := float(item.get("y", 0)) - _row_scroll
		var height := float(item.get("h", 0))
		if pos.y >= y and pos.y <= y + height:
			return int(item.get("index", -1))
	return -1


func _gutter_kind(pos: Vector2) -> String:
	if pos.x >= _gutter() or _row_index_at(pos) < 0:
		return ""
	if pos.x <= HANDLE:
		return "handle"
	return "label"


func _header_h() -> float:
	return HEADER_LONG if _layout.get("long") == true else HEADER


func _gutter() -> float:
	return GUTTER


func _track_width() -> float:
	var width := size.x - _gutter() - 12.0
	if _canvas != null and _canvas.size.x > 32.0:
		width = _canvas.size.x - _gutter()
	return maxf(width, 120.0)


func _start() -> int:
	return int(_layout.get("start", 0))


func _end() -> int:
	return int(_layout.get("end", _start()))


func _window_minutes() -> int:
	return maxi(_end() - _start(), 1)


func _fit_ppm() -> float:
	return _track_width() / float(_window_minutes())


func _max_ppm() -> float:
	return maxf(_fit_ppm(), 100.0 / TimeBoard.MAX_MINUTES_PER_100PX)


func _ppm() -> float:
	return TimeBoard.pixels_per_minute(_track_width(), _window_minutes(), _zoom_ppm, _fitted)


func _x_of(minute: int) -> float:
	return _gutter() + (float(minute) - float(_start()) - _scroll) * _ppm()


func _minute_at(x: float) -> float:
	return float(_start()) + _scroll + (x - _gutter()) / maxf(_ppm(), 0.001)


func _clamp_scroll() -> void:
	var visible := _track_width() / maxf(_ppm(), 0.001)
	_scroll = clampf(_scroll, 0.0, maxf(0.0, float(_window_minutes()) - visible))


func _content_height() -> float:
	var geom := _rows_geom()
	if geom.is_empty():
		return 0.0
	var last: Dictionary = geom[geom.size() - 1]
	return float(last.get("y", 0)) + float(last.get("h", 0)) - _header_h()


func _clamp_row_scroll() -> void:
	var view := 200.0
	if _canvas != null:
		view = maxf(_canvas.size.y - _header_h(), 1.0)
	_row_scroll = clampf(_row_scroll, 0.0, maxf(0.0, _content_height() - view))


func _ids() -> Array:
	return TimeBoard.row_ids(_layout)


func _selected_id() -> String:
	var ids := _ids()
	if _selected < 0 or _selected >= ids.size():
		return ""
	return str(ids[_selected])


func _index_of(id: String) -> int:
	if id == "":
		return 0
	var index := _ids().find(id)
	return index if index >= 0 else 0


func _reorder(from: int, to: int) -> void:
	var ids := _ids()
	if from < 0 or to < 0 or from >= ids.size() or to >= ids.size() or from == to:
		return
	var id = ids[from]
	ids.remove_at(from)
	ids.insert(mini(to, ids.size()), id)
	_keep_id = str(id)
	_selected = mini(to, ids.size() - 1)
	order_changed.emit(ids)


func _select_step(step: int) -> void:
	var count := _ids().size()
	if count == 0:
		return
	_selected = clampi(_selected + step, 0, count - 1)
	_tab_index = _tab_of_row(_selected)
	_reveal_selected()
	if _canvas != null:
		_canvas.queue_redraw()


func _reveal_selected() -> void:
	var geom := _rows_geom()
	if _selected < 0 or _selected >= geom.size() or _canvas == null:
		return
	var y := float(geom[_selected].get("y", 0)) - _header_h()
	var height := float(geom[_selected].get("h", 0))
	var view := maxf(_canvas.size.y - _header_h(), 1.0)
	if y < _row_scroll:
		_row_scroll = y
	elif y + height > _row_scroll + view:
		_row_scroll = y + height - view
	_clamp_row_scroll()


func _rebuild_tabs() -> void:
	_tabs = []
	var rows: Array = _layout.get("rows", []) if _layout.get("rows") is Array else []
	for index in rows.size():
		_tabs.append({"row": index, "card": null})
		var row: Dictionary = rows[index]
		var tracks: Dictionary = row.get("tracks", {}) if row.get("tracks") is Dictionary else {}
		var keys: Array = ["mark"] if str(row.get("kind", "")) == "evidence" else ["place", "activity", "event"]
		for key in keys:
			for card in TimeBoard.cards_of(_packed(tracks, str(key))):
				if card is Dictionary:
					_tabs.append({"row": index, "card": card})
	if _tab_index >= _tabs.size():
		_tab_index = 0


func _move_tab(forward: bool) -> void:
	if _tabs.is_empty():
		return
	var step := 1 if forward else -1
	_tab_index = posmod(_tab_index + step, _tabs.size())
	var entry: Dictionary = _tabs[_tab_index]
	_selected = int(entry.get("row", 0))
	_reveal_selected()
	if _canvas != null:
		_canvas.queue_redraw()


func _tab_of_row(index: int) -> int:
	for at in _tabs.size():
		var entry: Dictionary = _tabs[at]
		if int(entry.get("row", -1)) == index and entry.get("card") == null:
			return at
	return 0


func _activate() -> void:
	if _tab_index < 0 or _tab_index >= _tabs.size():
		_open_menu(_selected)
		return
	var entry: Dictionary = _tabs[_tab_index]
	var card = entry.get("card")
	if card is Dictionary:
		_list_cards = []
		_from_list = false
		_fill_detail(card)
		return
	_open_menu(int(entry.get("row", _selected)))


func _focused_card(card: Dictionary) -> bool:
	if _tab_index < 0 or _tab_index >= _tabs.size():
		return false
	var entry: Dictionary = _tabs[_tab_index]
	var current = entry.get("card")
	return current is Dictionary and str((current as Dictionary).get("id", "")) == str(card.get("id", "")) and str(card.get("id", "")) != ""


func _finger_span() -> float:
	var points: Array = _fingers.values()
	if points.size() < 2:
		return 0.0
	return (points[0] as Vector2).distance_to(points[1])


func _finger_mid() -> Vector2:
	var points: Array = _fingers.values()
	if points.size() < 2:
		return _press_pos
	return ((points[0] as Vector2) + (points[1] as Vector2)) * 0.5


func _font() -> Font:
	var font := get_theme_default_font()
	if font == null:
		font = ThemeDB.fallback_font
	return font


func _ellipsis(font: Font, text: String, width: float, size: int) -> String:
	if font == null or text == "" or width < 8.0:
		return ""
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x <= width:
		return text
	var cut := text
	while cut.length() > 1 and font.get_string_size(cut + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > width:
		cut = cut.substr(0, cut.length() - 1)
	return cut + "…"


func _bb(text: String) -> String:
	return text.replace("[", "[lb]")


class BoardCanvas extends Control:
	var host: TimeBoardView

	func _draw() -> void:
		if host != null:
			host.paint(self)

	func _gui_input(event: InputEvent) -> void:
		if host != null:
			host.canvas_input(event)
