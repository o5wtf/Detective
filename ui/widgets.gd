class_name UiWidgets
extends RefCounted


static func fill(node: Control) -> void:
	node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	node.size_flags_vertical = Control.SIZE_EXPAND_FILL


## Высота кнопки с переносом следует за текстом. Ширину не трогаем: её задаёт колонка.
static func fit_text_height(button: Button) -> void:
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.clip_text = true
	var depth := [0]
	var apply := func() -> void:
		if depth[0] > 0 or not is_instance_valid(button) or button.size.x < 40.0:
			return
		var font := button.get_theme_font("font")
		if font == null:
			return
		var font_size := button.get_theme_font_size("font_size")
		var width := maxf(40.0, button.size.x - 24.0)
		var text_size := font.get_multiline_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, width, font_size)
		var height := maxf(48.0, text_size.y + 20.0)
		if absf(button.custom_minimum_size.y - height) <= 1.0:
			return
		depth[0] += 1
		button.custom_minimum_size.y = height
		depth[0] -= 1
	button.resized.connect(apply)


static func button(text: String, node_name: String) -> Button:
	var control := Button.new()
	control.text = text
	control.name = node_name
	control.custom_minimum_size = Vector2(48, 48)
	return control


static func label(text: String, node_name: String = "") -> Label:
	var control := Label.new()
	control.text = text
	if node_name != "":
		control.name = node_name
	control.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return control


static func scrolling(content: Control) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)
	follow_width(scroll, content)
	return scroll


## У Label с переносом минимальная ширина — 0, и в прокрутке строка схлопывается
## в столбик. Ширину берём у видимой области, но не шире предков и без полосы
## прокрутки: иначе минимум раздувает прокрутку, та снова зовёт resized.
## Повторный вызов снимает прежний обработчик: иначе после free лямбда остаётся.
static func follow_width(scroll: ScrollContainer, content: Control) -> void:
	if scroll.has_meta("follow_width"):
		var previous: Callable = scroll.get_meta("follow_width")
		if scroll.resized.is_connected(previous):
			scroll.resized.disconnect(previous)
	var depth := [0]
	var apply := func() -> void:
		if depth[0] > 6 or not is_instance_valid(scroll) or not is_instance_valid(content):
			return
		var limit := scroll.size.x
		var host := scroll.get_parent() as Control
		while host != null:
			if host.size.x > 8.0:
				limit = minf(limit, host.size.x)
			host = host.get_parent() as Control
		var width := limit - v_gutter(scroll)
		if width <= 8.0 or absf(content.custom_minimum_size.x - width) <= 1.0:
			return
		depth[0] += 1
		content.custom_minimum_size.x = width
		depth[0] -= 1
	scroll.set_meta("follow_width", apply)
	scroll.resized.connect(apply)
	apply.call()


static func v_gutter(scroll: ScrollContainer) -> float:
	if scroll == null:
		return 12.0
	var mode := scroll.vertical_scroll_mode
	if mode == ScrollContainer.SCROLL_MODE_DISABLED or mode == ScrollContainer.SCROLL_MODE_SHOW_NEVER:
		return 0.0
	var bar := scroll.get_v_scroll_bar()
	var width := 0.0
	if bar != null:
		width = maxf(bar.get_combined_minimum_size().x, bar.custom_minimum_size.x)
	if width < 8.0:
		return 12.0
	return width
