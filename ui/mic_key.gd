class_name MicKey
extends RefCounted
## Клавиша микрофона. Буквы, цифры и знаки не назначаются. Esc — тоже: он занят «Назад».


static func allowed_code(code: int) -> bool:
	if code == KEY_SPACE:
		return true
	if code == KEY_NONE or _blocked(code) or _types_text(code):
		return false
	return true


static func accepted(event: InputEventKey) -> bool:
	if event == null or event.echo:
		return false
	var code := event.keycode
	if not allowed_code(code):
		return false
	if _is_modifier(code):
		return true
	if event.ctrl_pressed or event.alt_pressed or event.shift_pressed or event.meta_pressed:
		return false
	if event.unicode != 0 and code != KEY_SPACE:
		return false
	return true


static func label(code: int) -> String:
	if not allowed_code(code):
		return label(KEY_SPACE)
	match code:
		KEY_SPACE:
			return "Пробел"
		KEY_CTRL:
			return "Ctrl"
		KEY_ALT:
			return "Alt"
		KEY_SHIFT:
			return "Shift"
		KEY_META:
			return "Meta"
		KEY_CAPSLOCK:
			return "Caps Lock"
		_:
			return OS.get_keycode_string(code as Key)


static func _blocked(code: int) -> bool:
	return code == KEY_ESCAPE or code == KEY_BACK or code == KEY_TAB or code == KEY_BACKTAB \
		or code == KEY_ENTER or code == KEY_KP_ENTER or code == KEY_BACKSPACE \
		or code == KEY_UP or code == KEY_DOWN or code == KEY_LEFT or code == KEY_RIGHT


static func _types_text(code: int) -> bool:
	if code == KEY_SPACE:
		return false
	if code > 0 and code < KEY_SPECIAL:
		return true
	return code >= KEY_KP_MULTIPLY and code <= KEY_KP_9


static func _is_modifier(code: int) -> bool:
	return code == KEY_CTRL or code == KEY_ALT or code == KEY_SHIFT or code == KEY_META
