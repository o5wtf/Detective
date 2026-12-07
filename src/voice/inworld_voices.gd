class_name InworldVoices
extends RefCounted
## Старые псевдонимы дела и идентификаторы голосов Inworld.
## Список живых id: python3 tools/inworld_voices.py


const MALE := "Nikolai"
const FEMALE := "Svetlana"

## tts_voice дела → id, скорость (> 0.8), короткая английская манера.
const TABLE: Array[Dictionary] = [
	{"alias": "Algenib", "id": "Nikolai", "rate": 0.95, "manner": "gravelly low, mumbles"},
	{"alias": "Sulafat", "id": "Svetlana", "rate": 1.0, "manner": "low velvety"},
	{"alias": "Enceladus", "id": "Arkady", "rate": 1.0, "manner": "soft high breathy"},
	{"alias": "Gacrux", "id": "Tamara", "rate": 0.92, "manner": "old assertive"},
]


static func resolve(character: Dictionary) -> Dictionary:
	var voice: Dictionary = character.get("voice", {}) if character.get("voice") is Dictionary else {}
	var token := str(voice.get("tts_voice", "")).strip_edges()
	var gender := str(character.get("gender", "")).strip_edges()
	return _row(token, gender)


static func voice_id(token: String, gender: String = "") -> String:
	return str(_row(token, gender).get("id", FEMALE))


static func distinct(characters: Array) -> bool:
	var seen := {}
	for raw in characters:
		if raw is not Dictionary:
			continue
		var id := str(resolve(raw).get("id", ""))
		if id == "" or seen.has(id):
			return false
		seen[id] = true
	return seen.size() > 0


static func _row(token: String, gender: String) -> Dictionary:
	var named := token.strip_edges()
	for row in TABLE:
		if str(row.get("alias", "")) == named or str(row.get("id", "")) == named:
			return row
	var fallback := MALE if gender == "male" else FEMALE
	for old_voice in VoiceCast.VOICES:
		if named == old_voice.name:
			return {"alias": named, "id": fallback, "rate": 1.0, "manner": ""}
	return {"alias": "", "id": named if named != "" else fallback, "rate": 1.0, "manner": ""}
