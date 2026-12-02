extends Control

signal back_pressed
signal case_chosen(path: String)

var _list: VBoxContainer
var _issues: CaseIssues


func _ready() -> void:
	UiWidgets.fill(self)
	var backdrop := ColorRect.new()
	backdrop.color = NoirTheme.INK
	UiWidgets.fill(backdrop)
	add_child(backdrop)
	var margin := MarginContainer.new()
	UiWidgets.fill(margin)
	margin.add_theme_constant_override("margin_left", 48)
	margin.add_theme_constant_override("margin_right", 48)
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 28)
	add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	margin.add_child(box)
	var back := UiWidgets.button(UiStrings.BACK, "BackButton")
	back.custom_minimum_size = Vector2(160, 48)
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	back.pressed.connect(func() -> void: back_pressed.emit())
	box.add_child(back)
	var title := UiWidgets.label(UiStrings.CASE_PICK, "TitleLabel")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 36)
	title.add_theme_color_override("font_color", NoirTheme.GOLD)
	var serif := NoirTheme.serif()
	if serif != null:
		title.add_theme_font_override("font", serif)
	box.add_child(title)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 10)
	scroll.add_child(_list)
	for item in CaseLoader.list_builtin():
		_add_card(item)
	_issues = CaseIssues.new()
	_issues.name = "CaseIssues"
	UiWidgets.fill(_issues)
	add_child(_issues)


func consume_back() -> bool:
	return _issues != null and _issues.consume()


func _add_card(item: Dictionary) -> void:
	var case_id := str(item.get("id", "case"))
	var card := Button.new()
	card.name = "Case_%s" % case_id
	card.alignment = HORIZONTAL_ALIGNMENT_LEFT
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 76)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)
	var words := VBoxContainer.new()
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(words)
	var heading := UiWidgets.label(str(item.get("title", case_id)), "CaseTitle")
	heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	heading.add_theme_font_size_override("font_size", 20)
	var serif := NoirTheme.serif()
	if serif != null:
		heading.add_theme_font_override("font", serif)
	words.add_child(heading)
	var ok := bool(item.get("ok", false))
	var status := UiWidgets.label("", "StatusLabel")
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ok:
		status.text = UiStrings.CASE_NEW
		status.add_theme_color_override("font_color", NoirTheme.MUTED)
	else:
		status.text = "⚠ %s" % UiStrings.CASE_BROKEN_HINT
		status.add_theme_color_override("font_color", NoirTheme.GOLD)
	words.add_child(status)
	card.pressed.connect(_open.bind(item))
	_list.add_child(card)


func _open(item: Dictionary) -> void:
	if bool(item.get("ok", false)):
		case_chosen.emit(str(item.get("path", "")))
		return
	_issues.open(item.get("errors", []))
