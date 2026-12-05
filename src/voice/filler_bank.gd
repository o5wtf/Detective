class_name FillerBank
extends RefCounted
## Короткие междометия, пока персонаж ещё не ответил.


const FILLER_DELAY_MS := 500
const DIRECTORY := "res://assets/voice/fillers"

static var delay_ms := -1
static var last_line := ""
## Если >= 0, междометие считает время по этим миллисекундам, а не по кадрам.
static var clock_ms := -1


static func delay() -> int:
	if delay_ms >= 0:
		return delay_ms
	return FILLER_DELAY_MS


static func now_ms() -> int:
	if clock_ms >= 0:
		return clock_ms
	return Time.get_ticks_msec()


static func standard_lines() -> PackedStringArray:
	return PackedStringArray([
		GameLanguage.text("filler_hm"),
		GameLanguage.text("filler_nu"),
		GameLanguage.text("filler_sekundu"),
	])


static func lines_for(agent) -> PackedStringArray:
	if agent is Dictionary:
		var voice: Dictionary = (agent as Dictionary).get("voice", {}) if (agent as Dictionary).get("voice") is Dictionary else {}
		var listed: Array = voice.get("filler_lines", []) if voice.get("filler_lines") is Array else []
		var from_case := PackedStringArray()
		for line in listed:
			var text := str(line).strip_edges()
			if text == "":
				continue
			from_case.append(text)
			if from_case.size() == 3:
				break
		if not from_case.is_empty():
			return from_case
		return standard_lines()
	var custom := PackedStringArray()
	if agent != null:
		for line in agent.filler_lines:
			var text := str(line).strip_edges()
			if text == "":
				continue
			custom.append(text)
			if custom.size() == 3:
				break
	if not custom.is_empty():
		return custom
	return standard_lines()


static func pick(lines: PackedStringArray) -> String:
	if lines.is_empty():
		return ""
	var choice := lines[0]
	if lines.size() > 1:
		var start := 0
		for index in lines.size():
			if lines[index] == last_line:
				start = (index + 1) % lines.size()
				break
		choice = lines[start]
	last_line = choice
	return choice


static func builtin_path(voice: String, text: String) -> String:
	var slug := ""
	var standards := standard_lines()
	var files := PackedStringArray(["hm", "nu", "sekundu"])
	for index in standards.size():
		if standards[index] == text and index < files.size():
			slug = files[index]
			break
	var folder := voice.strip_edges().to_lower()
	if slug == "" or folder == "":
		return ""
	var path := "%s/%s/%s.wav" % [DIRECTORY, folder, slug]
	if FileAccess.file_exists(path):
		return path
	return ""


static func allowed() -> bool:
	var store := SettingsStore.load_current()
	return store.voice_enabled and store.fillers and not store.on_tap


static func controls_enabled() -> bool:
	return true
