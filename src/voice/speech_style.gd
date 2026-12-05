class_name SpeechStyle
extends RefCounted
## Стиль синтеза: манера персонажа, эмоция реплики и сила, которую посчитал код.
## Пустой результат значит, что speechMetadata не отправляется.


static func compose(voice_style: String, emotion: String, strength: String) -> String:
	var parts := PackedStringArray()
	var manner := voice_style.strip_edges()
	if manner != "":
		parts.append(manner)
	var mood := VoiceCast.style_for(emotion)
	if mood != "":
		parts.append(mood)
	var force := strength_phrase(strength)
	if force != "":
		parts.append(force)
	return ", ".join(parts)


static func strength_phrase(raw: String) -> String:
	match raw.strip_edges().to_lower():
		"slight":
			return "слегка"
		"noticeable":
			return "заметно"
		"extreme":
			return "на пределе"
		_:
			return ""
