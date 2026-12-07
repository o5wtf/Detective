extends TestCase


func test_blue_siren_voices_are_distinct_provisional_picks() -> void:
	var case_data: Dictionary = load_json("res://cases/blue_siren.json")
	var characters: Array = case_data.get("characters", [])
	assert_true(InworldVoices.distinct(characters))
	assert_eq(str(InworldVoices.resolve(_character(characters, "malone")).get("id", "")), "Nikolai")
	assert_eq(str(InworldVoices.resolve(_character(characters, "vivian")).get("id", "")), "Svetlana")
	assert_eq(str(InworldVoices.resolve(_character(characters, "pratt")).get("id", "")), "Arkady")
	assert_eq(str(InworldVoices.resolve(_character(characters, "agnes")).get("id", "")), "Tamara")
	assert_true(float(InworldVoices.resolve(_character(characters, "agnes")).get("rate", 0.0)) > 0.8)
	assert_eq(InworldVoices.voice_id("CustomUS"), "CustomUS")
	assert_eq(InworldVoices.voice_id("workspace/custom-id"), "workspace/custom-id")
	assert_eq(InworldVoices.voice_id("", "male"), InworldVoices.MALE)
	assert_eq(InworldVoices.voice_id("", "female"), InworldVoices.FEMALE)


func _character(rows: Array, id: String) -> Dictionary:
	for raw in rows:
		if raw is Dictionary and str((raw as Dictionary).get("id", "")) == id:
			return raw
	return {}


func load_json(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}
