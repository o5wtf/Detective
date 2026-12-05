class_name InworldSteering
extends RefCounted
## Английская скобка Inworld: манера персонажа, эмоция и сила из кода.
## Один nuance актёра дописывается, если он из списка. Нейтральная строка без оттенка — без скобки.


const NUANCES := {
	"whisper": "whispering",
	"sarcastic": "sarcastic",
	"gritted": "through gritted teeth",
	"hurried": "hurried",
	"mocking": "mocking",
	"holding": "holding back anger",
	"trembling": "trembling",
	"breathless": "breathless",
	"flat": "flat",
	"drawling": "drawling",
}

const EMOTIONS := {
	"angry": "angry",
	"calm": "calm",
	"contemptuous": "contemptuous",
	"controlled": "controlled",
	"nervous": "nervous",
	"sad": "sad",
	"scared": "frightened",
	"confused": "confused",
	"guilty": "guilty",
	"pleased": "pleased",
}

const SOUNDS := {
	"laugh": "laugh",
	"breathe": "breathe",
	"clear_throat": "clear throat",
	"sigh": "sigh",
	"cough": "cough",
	"yawn": "yawn",
}


static func pack(character: Dictionary, emotion: String, strength: String, nuance: String, sound: String, delivery: String) -> String:
	var row := InworldVoices.resolve(character)
	var words := _words(str(row.get("manner", "")), emotion, strength, nuance)
	var noise := _sound(sound)
	var mode := _delivery(delivery)
	var rate := "%.2f" % float(row.get("rate", 1.0))
	return "iw|%s|%s|%s|%s" % [mode, rate, words, noise]


static func pack_stable(token: String, gender: String = "") -> String:
	var row := InworldVoices._row(token, gender)
	var rate := "%.2f" % float(row.get("rate", 1.0))
	return "iw|STABLE|%s||" % rate


static func unpack(style: String) -> Dictionary:
	var text := style.strip_edges()
	if not text.begins_with("iw|"):
		return {"ok": false, "delivery": "BALANCED", "rate": 1.0, "words": "", "sound": ""}
	var parts := text.split("|", true)
	while parts.size() < 5:
		parts.append("")
	return {
		"ok": true,
		"delivery": _delivery(parts[1]),
		"rate": clampf(float(parts[2]) if parts[2] != "" else 1.0, 0.8, 1.5),
		"words": parts[3].strip_edges(),
		"sound": _sound(parts[4]),
	}


static func spoken_text(clean_line: String, style: String) -> String:
	var plan := unpack(style)
	var line := clean_line.strip_edges()
	var tags := PackedStringArray()
	if str(plan.get("sound", "")) != "":
		tags.append("[%s]" % str(plan.get("sound")))
	var words := str(plan.get("words", "")).strip_edges()
	if words != "":
		tags.append("[%s]" % words)
	if tags.is_empty():
		return line
	return "%s %s" % [" ".join(tags), line]


static func delivery_for_step(step: String) -> String:
	match step.strip_edges():
		"on_edge", "breakdown":
			return "CREATIVE"
		_:
			return "BALANCED"


static func _words(manner: String, emotion: String, strength: String, nuance: String) -> String:
	var mood := str(EMOTIONS.get(emotion.strip_edges().to_lower(), ""))
	var shade := str(NUANCES.get(nuance.strip_edges().to_lower(), ""))
	var quiet := mood == "" or mood == "calm"
	if quiet and shade == "" and strength.strip_edges().to_lower() != "extreme":
		return ""
	var bits := PackedStringArray()
	var force := _strength(strength)
	if force != "" and mood != "":
		bits.append("%s %s" % [force, mood])
	elif mood != "":
		bits.append(mood)
	if shade != "":
		bits.append(shade)
	var habit := manner.strip_edges()
	if habit != "" and not quiet:
		bits.append(habit)
	var joined := ", ".join(bits)
	if joined.length() > 80:
		return joined.substr(0, 80).strip_edges()
	return joined


static func _strength(raw: String) -> String:
	match raw.strip_edges().to_lower():
		"slight":
			return "slightly"
		"noticeable":
			return "noticeably"
		"extreme":
			return "extremely"
		_:
			return ""


static func _sound(raw: String) -> String:
	return str(SOUNDS.get(raw.strip_edges().to_lower().replace(" ", "_"), ""))


static func _delivery(raw: String) -> String:
	match raw.strip_edges().to_upper():
		"STABLE":
			return "STABLE"
		"CREATIVE":
			return "CREATIVE"
		_:
			return "BALANCED"
