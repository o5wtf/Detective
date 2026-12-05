class_name ReplyCheck
extends RefCounted
## Проверки реплики до показа (AI_PROTOCOL §4.6). Мягкие ошибки чинятся здесь, грубые — повод повтора.

const NUANCES: Array = ["", "whisper", "sarcastic", "gritted", "hurried", "mocking", "holding", "trembling", "breathless", "flat", "drawling"]
const SOUNDS: Array = ["", "laugh", "breathe", "clear_throat", "sigh", "cough", "yawn"]


static func read(result: Dictionary) -> Dictionary:
	var body = result.get("json", {})
	if body is Dictionary and not (body as Dictionary).is_empty():
		return (body as Dictionary).duplicate(true)
	return _parse(str(result.get("raw_text", "")))


static func hard_problem(data: Dictionary, language: String) -> String:
	var reply := str(data.get("reply", "")).strip_edges()
	if reply == "":
		return "empty"
	if wrong_language(reply, language):
		return "language"
	if service_marks(reply):
		return "marks"
	return ""


static func soften(data: Dictionary, allowed: Array, previous: String) -> Dictionary:
	var copy := data.duplicate(true)
	var emotion := str(copy.get("emotion", "")).strip_edges().to_lower()
	if not allowed.has(emotion):
		emotion = previous if allowed.has(previous) else (str(allowed[0]) if not allowed.is_empty() else "neutral")
	copy["emotion"] = emotion
	var tactic := str(copy.get("tactic", "")).strip_edges()
	var impact: Variant = _impact(copy.get("impact"))
	var known := tactic == "question" or tactic == "accusation" or tactic == "threat" or tactic == "rudeness" or tactic == "sympathy" or tactic == "flattery" or tactic.begins_with("topic:")
	copy["marks_ok"] = known and impact != null
	if not known or impact == null:
		copy["tactic"] = "question"
		copy["impact"] = 0
	else:
		copy["tactic"] = tactic
		copy["impact"] = impact
	copy["remark"] = shown_remark(str(copy.get("remark", "")))
	copy["reply"] = without_service_labels(str(copy.get("reply", "")))
	var nuance := str(copy.get("nuance", "")).strip_edges().to_lower()
	copy["nuance"] = nuance if NUANCES.has(nuance) else ""
	var sound := str(copy.get("sound", "")).strip_edges().to_lower().replace(" ", "_")
	if sound == "clearthroat":
		sound = "clear_throat"
	copy["sound"] = sound if SOUNDS.has(sound) else ""
	copy["voiced"] = _labels(copy.get("voiced"))
	copy["gives_evidence"] = _labels(copy.get("gives_evidence"))
	return copy


static func wrong_language(text: String, language: String) -> bool:
	if language != "ru":
		return false
	var letters := 0
	var cyrillic := 0
	for index in text.length():
		var ch := text.substr(index, 1)
		if not _letter(ch):
			continue
		letters += 1
		var code := ch.unicode_at(0)
		if code >= 0x0400 and code <= 0x04FF:
			cyrillic += 1
	if letters < 12:
		return false
	return float(cyrillic) / float(letters) < 0.5


static func service_marks(text: String) -> bool:
	var upper := text.to_upper()
	if upper.contains("ТВОЯ ВЕРСИЯ") or upper.contains("УЛИКА У ТЕБЯ"):
		return true
	var current := ""
	for index in text.length() + 1:
		var ch := "" if index == text.length() else text.substr(index, 1)
		if ch != "" and (_letter(ch) or ch.is_valid_int()):
			current += ch
			continue
		if _bare_label(current):
			return true
		current = ""
	return false


static func normalize(text: String) -> String:
	var out := ""
	var spaced := false
	for index in text.strip_edges().length():
		var ch := text.strip_edges().substr(index, 1).to_lower()
		if ch == " " or ch == "\n" or ch == "\t" or ch == "\r":
			if not spaced and out != "":
				out += " "
			spaced = true
		else:
			spaced = false
			out += ch
	return out.strip_edges()


static func repeats(reply: String, earlier: PackedStringArray) -> bool:
	var current := normalize(reply)
	if current.length() < 8:
		return false
	for line in earlier:
		if normalize(line) == current:
			return true
	return false


static func remark_repeats(remark: String, earlier: PackedStringArray) -> bool:
	var current := shown_remark(remark)
	if current == "":
		return false
	for line in earlier:
		if shown_remark(line) == current:
			return true
	return false


## Служебные пометки подсказки не показываем. Саму фразу после пометки не трогаем.
const SERVICE_LABELS: PackedStringArray = [
	"время словами:",
	"что делал:",
	"где был:",
	"событие:",
	"говори:",
	"суть:",
]


static func without_service_labels(text: String) -> String:
	var source := text
	var lower := source.to_lower()
	var index := 0
	var out := ""
	while index < source.length():
		var taken := _service_label_at(lower, index)
		if taken > 0 and _label_boundary(source, index):
			index += taken
			continue
		out += source.substr(index, 1)
		index += 1
	return _collapse_spaces(out)


static func _service_label_at(lower: String, index: int) -> int:
	for label in SERVICE_LABELS:
		if lower.substr(index, label.length()) == label:
			return label.length()
	return 0


static func _label_boundary(text: String, index: int) -> bool:
	if index <= 0:
		return true
	return not _letter(text.substr(index - 1, 1))


static func _collapse_spaces(text: String) -> String:
	var lines: PackedStringArray = []
	for raw in text.split("\n"):
		var line := ""
		var spaced := false
		for index in str(raw).length():
			var ch := str(raw).substr(index, 1)
			if ch == " " or ch == "\t":
				if not spaced and line != "":
					line += " "
				spaced = true
			else:
				spaced = false
				line += ch
		lines.append(line.strip_edges())
	return "\n".join(lines).strip_edges()


## На экране ремарка всегда со строчной и без точки в конце.
static func shown_remark(text: String) -> String:
	var words := text.strip_edges().split(" ", false)
	var head: PackedStringArray = []
	var limit := mini(words.size(), 10)
	for index in limit:
		head.append(str(words[index]))
	var joined := " ".join(head).strip_edges()
	if joined == "":
		return ""
	var first := joined.substr(0, 1)
	if _letter(first):
		joined = first.to_lower() + joined.substr(1)
	while joined.ends_with(".") or joined.ends_with("。"):
		joined = joined.substr(0, joined.length() - 1).strip_edges()
	return joined


static func _parse(text: String) -> Dictionary:
	var trimmed := text.strip_edges()
	if trimmed.begins_with("```"):
		var lines := trimmed.split("\n")
		if lines.size() >= 2 and str(lines[0]).begins_with("```"):
			lines.remove_at(0)
		if lines.size() >= 1 and str(lines[lines.size() - 1]).strip_edges() == "```":
			lines.remove_at(lines.size() - 1)
		trimmed = "\n".join(lines).strip_edges()
	var start := trimmed.find("{")
	var finish := trimmed.rfind("}")
	if start >= 0 and finish > start:
		trimmed = trimmed.substr(start, finish - start + 1)
	var parsed: Variant = JSON.parse_string(trimmed)
	return parsed if parsed is Dictionary else {}


static func _impact(value: Variant) -> Variant:
	var number := 0
	if value is int or value is float:
		number = int(value)
	elif str(value).is_valid_int():
		number = int(str(value))
	else:
		return null
	if number < -3 or number > 5:
		return null
	return number


static func _labels(value: Variant) -> Array:
	var found: Array = []
	if not (value is Array):
		return found
	for item in value:
		var label := str(item).strip_edges()
		if label != "" and not found.has(label):
			found.append(label)
	return found


static func _bare_label(token: String) -> bool:
	if token.length() < 2:
		return false
	var head := token.substr(0, 1).to_lower()
	if head != "s" and head != "c" and head != "b":
		return false
	return token.substr(1).is_valid_int()


static func _letter(ch: String) -> bool:
	return ch.length() == 1 and ch.to_lower() != ch.to_upper()
