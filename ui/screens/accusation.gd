class_name AccusationView
extends Control
## Экран обвинения: три блока, верное закрепляется, неверное помечается.

signal closed
signal solved

var _case: Label
var _scroll: ScrollContainer
var _page: VBoxContainer
var _wide_row: HBoxContainer
var _narrow_col: VBoxContainer
var _killer_heading: Label
var _killer_list: VBoxContainer
var _motive_list: VBoxContainer
var _method_list: VBoxContainer
var _killer_panel: PanelContainer
var _motive_panel: PanelContainer
var _method_panel: PanelContainer
var _submit: Button
var _killer := ""
var _motive := ""
var _method := ""
var _wrong_killer := ""
var _wrong_motive := ""
var _wrong_method := ""
var _wide := true

const _WRONG := Color("8a4638")
const _WRONG_BG := Color("3a221c")
const _RIGHT_BG := Color("243028")
const _PANEL := Color("1c1914")


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	UiWidgets.fill(self)
	var backdrop := ColorRect.new()
	backdrop.color = NoirTheme.INK
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UiWidgets.fill(backdrop)
	add_child(backdrop)
	var margin := MarginContainer.new()
	margin.name = "AccusationMargin"
	UiWidgets.fill(margin)
	margin.add_theme_constant_override("margin_left", 36)
	margin.add_theme_constant_override("margin_right", 36)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	add_child(margin)
	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 14)
	margin.add_child(page)
	page.add_child(_title())
	page.add_child(_rule())
	_case = UiWidgets.label("", "AccusationCase")
	_case.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_case.add_theme_color_override("font_color", NoirTheme.MUTED)
	_case.add_theme_font_size_override("font_size", 18)
	page.add_child(_case)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(_scroll)
	_page = VBoxContainer.new()
	_page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_page.add_theme_constant_override("separation", 12)
	_scroll.add_child(_page)
	UiWidgets.follow_width(_scroll, _page)
	_wide_row = HBoxContainer.new()
	_wide_row.add_theme_constant_override("separation", 14)
	_wide_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wide_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_page.add_child(_wide_row)
	_narrow_col = VBoxContainer.new()
	_narrow_col.add_theme_constant_override("separation", 14)
	_narrow_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_narrow_col.visible = false
	_page.add_child(_narrow_col)
	_killer_panel = _column(UiStrings.KILLER, "KillerHeading")
	_motive_panel = _column(UiStrings.MOTIVE, "MotiveHeading")
	_method_panel = _column(UiStrings.METHOD, "MethodHeading")
	_killer_heading = _killer_panel.find_child("KillerHeading", true, false) as Label
	_killer_list = _killer_panel.find_child("Choices", true, false) as VBoxContainer
	_motive_list = _motive_panel.find_child("Choices", true, false) as VBoxContainer
	_method_list = _method_panel.find_child("Choices", true, false) as VBoxContainer
	_wide_row.add_child(_killer_panel)
	_wide_row.add_child(_motive_panel)
	_wide_row.add_child(_method_panel)
	page.add_child(_actions())
	resized.connect(_layout)
	_apply_safe()
	_layout()


func open_view() -> void:
	_killer = ""
	_motive = ""
	_method = ""
	_wrong_killer = ""
	_wrong_motive = ""
	_wrong_method = ""
	visible = true
	refresh()


func refresh() -> void:
	var view := Game.accusation_view()
	_case.text = str(view.get("title", ""))
	_killer_heading.text = str(view.get("culprit_label", UiStrings.KILLER))
	var locked_killer := str(view.get("locked_killer", ""))
	var locked_motive := str(view.get("locked_motive", ""))
	var locked_method := str(view.get("locked_method", ""))
	if locked_killer != "":
		_killer = locked_killer
	if locked_motive != "":
		_motive = locked_motive
	if locked_method != "":
		_method = locked_method
	_fill(_killer_list, "killer", view.get("killers", []))
	_fill(_motive_list, "motive", view.get("motives", []))
	_fill(_method_list, "method", view.get("methods", []))
	_paint(_killer_list, _killer, _wrong_killer, locked_killer != "")
	_paint(_motive_list, _motive, _wrong_motive, locked_motive != "")
	_paint(_method_list, _method, _wrong_method, locked_method != "")
	_sync_submit()


func _title() -> Label:
	var title := Label.new()
	title.name = "AccuseTitle"
	title.text = UiStrings.ACCUSATION
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", NoirTheme.PAPER)
	var serif := NoirTheme.serif()
	if serif != null:
		title.add_theme_font_override("font", serif)
	return title


func _rule() -> CenterContainer:
	var center := CenterContainer.new()
	var line := ColorRect.new()
	line.custom_minimum_size = Vector2(180, 2)
	line.color = NoirTheme.GOLD
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(line)
	return center


func _column(heading: String, node_name: String) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _frame(_PANEL, Color("6b5a40"), 1))
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_child(box)
	var title := Label.new()
	title.name = node_name
	title.text = heading
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", NoirTheme.PAPER)
	var serif := NoirTheme.serif()
	if serif != null:
		title.add_theme_font_override("font", serif)
	box.add_child(title)
	var list := VBoxContainer.new()
	list.name = "Choices"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	box.add_child(list)
	return panel


func _actions() -> HFlowContainer:
	var row := HFlowContainer.new()
	row.name = "AccusationActions"
	row.alignment = FlowContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("h_separation", 16)
	row.add_theme_constant_override("v_separation", 10)
	_submit = UiWidgets.button(UiStrings.SUBMIT_ACCUSATION, "SubmitAccusation")
	_submit.custom_minimum_size = Vector2(280, 48)
	_submit.disabled = true
	_gold(_submit)
	var dim := _frame(Color("2a261f"), NoirTheme.LINE, 1)
	dim.content_margin_left = 16
	dim.content_margin_right = 16
	_submit.add_theme_stylebox_override("disabled", dim)
	_submit.add_theme_color_override("font_disabled_color", NoirTheme.MUTED)
	_submit.pressed.connect(_submit_accusation)
	row.add_child(_submit)
	var back := UiWidgets.button(UiStrings.RETURN_CASE, "ReturnButton")
	back.custom_minimum_size = Vector2(280, 48)
	_outline(back)
	back.pressed.connect(func() -> void: closed.emit())
	row.add_child(back)
	return row


func _fill(list: VBoxContainer, kind: String, rows: Array) -> void:
	for child in list.get_children():
		child.free()
	var index := 0
	for row in rows:
		var value := ""
		var text := ""
		if kind == "killer" and row is Dictionary:
			value = str((row as Dictionary).get("id", ""))
			text = str((row as Dictionary).get("name", value))
		else:
			value = str(row)
			text = value
		if value == "":
			continue
		list.add_child(_choice(kind, value, text, index))
		index += 1


func _choice(kind: String, value: String, text: String, index: int) -> Button:
	var button := Button.new()
	if kind == "killer":
		button.name = "Option_killer_%s" % value
	else:
		button.name = "Option_%s_%d" % [kind, index]
	button.text = text
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.clip_text = true
	button.custom_minimum_size = Vector2(0, 48)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_ALL
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.set_meta("kind", kind)
	button.set_meta("value", value)
	button.pressed.connect(_pick.bind(kind, value))
	var radio := Label.new()
	radio.name = "Radio"
	radio.text = "○"
	radio.mouse_filter = Control.MOUSE_FILTER_IGNORE
	radio.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	radio.offset_left = 12
	radio.offset_right = 32
	radio.offset_top = -14
	radio.offset_bottom = 14
	button.add_child(radio)
	var pill := PanelContainer.new()
	pill.name = "Mark"
	pill.visible = false
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	pill.offset_left = -118
	pill.offset_right = -10
	pill.offset_top = -16
	pill.offset_bottom = 16
	var mark := Label.new()
	mark.name = "MarkText"
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pill.add_child(mark)
	button.add_child(pill)
	return button


func _pick(kind: String, value: String) -> void:
	var list := _list_for(kind)
	if list != null and bool(_locked_meta(list)):
		return
	match kind:
		"killer":
			_killer = value
			_wrong_killer = ""
		"motive":
			_motive = value
			_wrong_motive = ""
		"method":
			_method = value
			_wrong_method = ""
	_paint(_killer_list, _killer, _wrong_killer, _locked_meta(_killer_list))
	_paint(_motive_list, _motive, _wrong_motive, _locked_meta(_motive_list))
	_paint(_method_list, _method, _wrong_method, _locked_meta(_method_list))
	_sync_submit()


func _submit_accusation() -> void:
	if _submit.disabled:
		return
	var result := Game.accuse(_killer, _motive, _method)
	_wrong_killer = "" if result.get("killer_ok") == true else _killer
	_wrong_motive = "" if result.get("motive_ok") == true else _motive
	_wrong_method = "" if result.get("method_ok") == true else _method
	refresh()
	if result.get("solved") == true:
		solved.emit()


func _sync_submit() -> void:
	_submit.disabled = _killer == "" or _motive == "" or _method == ""


func _paint(list: VBoxContainer, selected: String, wrong: String, locked: bool) -> void:
	for child in list.get_children():
		if not (child is Button):
			continue
		var button := child as Button
		var value := str(button.get_meta("value", ""))
		var right := locked and value == selected
		var bad := wrong != "" and value == wrong and not right
		var on := selected != "" and value == selected
		button.set_meta("locked", locked)
		var radio := button.get_node_or_null("Radio") as Label
		if radio != null:
			radio.text = "●" if on else "○"
			var radio_color := NoirTheme.MUTED
			if bad:
				radio_color = _WRONG
			elif on:
				radio_color = NoirTheme.GOLD
			radio.add_theme_color_override("font_color", radio_color)
		var pill := button.get_node_or_null("Mark") as PanelContainer
		var mark := button.get_node_or_null("Mark/MarkText") as Label
		if pill != null and mark != null:
			pill.visible = right or bad
			mark.text = UiStrings.MARK_RIGHT if right else UiStrings.MARK_WRONG
			mark.add_theme_color_override("font_color", NoirTheme.INK if right else NoirTheme.PAPER)
			pill.add_theme_stylebox_override("panel", _pill(NoirTheme.GOOD if right else _WRONG))
		var border := NoirTheme.LINE
		var fill := NoirTheme.BUTTON
		if bad:
			border = _WRONG
			fill = _WRONG_BG
		elif right:
			border = NoirTheme.GOOD
			fill = _RIGHT_BG
		elif on:
			border = NoirTheme.GOLD
			fill = NoirTheme.BUTTON_HOVER
		var box := _choice_box(fill, border)
		button.add_theme_stylebox_override("normal", box)
		button.add_theme_stylebox_override("hover", box)
		button.add_theme_stylebox_override("pressed", box)
		button.add_theme_stylebox_override("focus", _choice_box(fill, NoirTheme.GOLD))
		button.add_theme_color_override("font_color", NoirTheme.PAPER)
		button.add_theme_color_override("font_hover_color", NoirTheme.PAPER)
		button.add_theme_color_override("font_pressed_color", NoirTheme.PAPER)


func _list_for(kind: String) -> VBoxContainer:
	match kind:
		"killer":
			return _killer_list
		"motive":
			return _motive_list
		"method":
			return _method_list
	return null


func _locked_meta(list: VBoxContainer) -> bool:
	for child in list.get_children():
		if child is Button:
			return bool((child as Button).get_meta("locked", false))
	return false


func _apply_safe() -> void:
	var margin := get_node_or_null("AccusationMargin") as MarginContainer
	if margin == null:
		return
	var left := 36
	var top := 24
	var right := 36
	var bottom := 24
	var screen := DisplayServer.screen_get_size()
	if screen.x > 0 and screen.y > 0:
		var safe := DisplayServer.get_display_safe_area()
		left = maxi(left, safe.position.x)
		top = maxi(top, safe.position.y)
		right = maxi(right, screen.x - safe.position.x - safe.size.x)
		bottom = maxi(bottom, screen.y - safe.position.y - safe.size.y)
	margin.add_theme_constant_override("margin_left", left)
	margin.add_theme_constant_override("margin_top", top)
	margin.add_theme_constant_override("margin_right", right)
	margin.add_theme_constant_override("margin_bottom", bottom)


func _layout() -> void:
	var wide := size.x < 2.0 or size.x >= 1000.0
	if wide == _wide and _killer_panel.get_parent() != null:
		return
	_wide = wide
	var host: Node = _wide_row if wide else _narrow_col
	_wide_row.visible = wide
	_narrow_col.visible = not wide
	for panel in [_killer_panel, _motive_panel, _method_panel]:
		if panel.get_parent() != host:
			panel.reparent(host)
		panel.size_flags_vertical = Control.SIZE_EXPAND_FILL if wide else Control.SIZE_SHRINK_BEGIN


func _choice_box(fill: Color, border: Color) -> StyleBoxFlat:
	var box := _frame(fill, border, 1)
	box.content_margin_left = 36
	box.content_margin_right = 124
	box.content_margin_top = 10
	box.content_margin_bottom = 10
	return box


func _pill(fill: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.set_corner_radius_all(8)
	box.content_margin_left = 8
	box.content_margin_right = 8
	box.content_margin_top = 3
	box.content_margin_bottom = 3
	return box


func _frame(fill: Color, border: Color, width: int) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = border
	box.set_border_width_all(width)
	box.set_corner_radius_all(8)
	box.content_margin_left = 12
	box.content_margin_right = 12
	box.content_margin_top = 8
	box.content_margin_bottom = 8
	return box


func _gold(button: Button) -> void:
	var box := _frame(NoirTheme.GOLD, NoirTheme.GOLD, 0)
	box.content_margin_left = 16
	box.content_margin_right = 16
	button.add_theme_stylebox_override("normal", box)
	button.add_theme_stylebox_override("hover", box)
	button.add_theme_stylebox_override("pressed", box)
	button.add_theme_stylebox_override("focus", box)
	button.add_theme_color_override("font_color", NoirTheme.INK)
	button.add_theme_color_override("font_hover_color", NoirTheme.INK)
	button.add_theme_color_override("font_pressed_color", NoirTheme.INK)
	button.add_theme_color_override("font_focus_color", NoirTheme.INK)


func _outline(button: Button) -> void:
	var box := _frame(Color("1a1814"), NoirTheme.GOLD, 1)
	box.content_margin_left = 16
	box.content_margin_right = 16
	button.add_theme_stylebox_override("normal", box)
	button.add_theme_stylebox_override("hover", box)
	button.add_theme_stylebox_override("pressed", box)
	button.add_theme_stylebox_override("focus", box)
	button.add_theme_color_override("font_color", NoirTheme.PAPER)
	button.add_theme_color_override("font_hover_color", NoirTheme.PAPER)
	button.add_theme_color_override("font_pressed_color", NoirTheme.GOLD)
	button.add_theme_color_override("font_focus_color", NoirTheme.PAPER)
