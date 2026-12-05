class_name VoiceCast
extends RefCounted
## Голос персонажа для Gemini TTS. Поле дела важнее пола.


const MALE := "Charon"
const FEMALE := "Kore"
const EMOTIONS: PackedStringArray = [
	"angry", "calm", "contemptuous", "controlled", "nervous", "sad", "scared",
	"confused", "guilty", "pleased",
]
## Имена готовых голосов Gemini. Редактор предлагает их по полу персонажа.
const VOICES: Array[Dictionary] = [
	{"name": "Achernar", "gender": "female"},
	{"name": "Achird", "gender": "male"},
	{"name": "Algenib", "gender": "male"},
	{"name": "Algieba", "gender": "male"},
	{"name": "Alnilam", "gender": "male"},
	{"name": "Aoede", "gender": "female"},
	{"name": "Autonoe", "gender": "female"},
	{"name": "Callirrhoe", "gender": "female"},
	{"name": "Charon", "gender": "male"},
	{"name": "Despina", "gender": "female"},
	{"name": "Enceladus", "gender": "male"},
	{"name": "Erinome", "gender": "female"},
	{"name": "Fenrir", "gender": "male"},
	{"name": "Gacrux", "gender": "female"},
	{"name": "Iapetus", "gender": "male"},
	{"name": "Kore", "gender": "female"},
	{"name": "Laomedeia", "gender": "female"},
	{"name": "Leda", "gender": "female"},
	{"name": "Orus", "gender": "male"},
	{"name": "Puck", "gender": "male"},
	{"name": "Pulcherrima", "gender": "female"},
	{"name": "Rasalgethi", "gender": "male"},
	{"name": "Sadachbia", "gender": "male"},
	{"name": "Sadaltager", "gender": "male"},
	{"name": "Schedar", "gender": "male"},
	{"name": "Sulafat", "gender": "female"},
	{"name": "Umbriel", "gender": "male"},
	{"name": "Vindemiatrix", "gender": "female"},
	{"name": "Zephyr", "gender": "female"},
	{"name": "Zubenelgenubi", "gender": "male"},
]


static func voice_for(agent) -> String:
	if agent == null:
		return FEMALE
	if agent is Dictionary:
		return voice_of(agent)
	var named := str(agent.tts_voice).strip_edges()
	if _name_ok(named):
		return named
	if str(agent.gender) == "male":
		return MALE
	return FEMALE


static func voice_of(character: Dictionary) -> String:
	var voice: Dictionary = character.get("voice", {}) if character.get("voice") is Dictionary else {}
	var named := str(voice.get("tts_voice", "")).strip_edges()
	if _name_ok(named):
		return named
	if str(character.get("gender", "")) == "male":
		return MALE
	return FEMALE


static func manner_of(character: Dictionary) -> String:
	var voice: Dictionary = character.get("voice", {}) if character.get("voice") is Dictionary else {}
	return str(voice.get("voice_style", "")).strip_edges()


static func greeting_style(character: Dictionary) -> String:
	var temper: Dictionary = character.get("temperament", {}) if character.get("temperament") is Dictionary else {}
	var step := str(temper.get("start", "relaxed"))
	var tension := int(Tension.START.get(step, 10))
	return SpeechStyle.compose(manner_of(character), str(character.get("starting_emotion", "neutral")), Tension.strength_of(tension))


static func style_for(emotion: String) -> String:
	var value := emotion.strip_edges().to_lower()
	if EMOTIONS.has(value):
		return value
	return ""


static func _name_ok(value: String) -> bool:
	if value.length() < 2 or value.length() > 32:
		return false
	var pattern := RegEx.new()
	pattern.compile("^[A-Za-z][A-Za-z0-9]+$")
	return pattern.search(value) != null
