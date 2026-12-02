class_name Openness
extends RefCounted
## Насколько персонаж говорит о своей жизни. В промпт идёт фраза, не номер.


const GRADES: PackedStringArray = ["closed", "reserved", "ordinary", "talkative", "chatty"]


static func grade_of(character: Dictionary) -> String:
	var value := str(character.get("openness", "ordinary")).strip_edges()
	if GRADES.has(value):
		return value
	return "ordinary"


static func effective(base: String, step: String, emotion: String) -> String:
	var index := GRADES.find(base)
	if index < 0:
		index = 2
	if step == "on_edge" or step == "breakdown":
		index -= 1
	elif emotion == "calm" or emotion == "pleased":
		index += 1
	return GRADES[clampi(index, 0, GRADES.size() - 1)]


static func phrase(grade: String) -> String:
	var key := "openness_%s" % (grade if GRADES.has(grade) else "ordinary")
	return PromptCopy.text(key)


static func topics(character: Dictionary) -> PackedStringArray:
	var found: PackedStringArray = []
	var rows = character.get("closed_topics", [])
	if rows is Array:
		for item in rows:
			var text := str(item).strip_edges()
			if text != "" and found.size() < 2:
				found.append(text)
	return found
