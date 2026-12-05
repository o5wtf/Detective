class_name GreetingPlan
extends RefCounted
## Короткие приветствия из поля greeting. Сюжета дела здесь нет.


static func jobs(case_data, voice_on: bool, gemini: bool) -> Array:
	var planned: Array = []
	if case_data == null or not voice_on or not gemini:
		return planned
	if case_data is Dictionary:
		var rows: Array = (case_data as Dictionary).get("characters", []) if (case_data as Dictionary).get("characters") is Array else []
		for raw in rows:
			if raw is not Dictionary:
				continue
			var character := raw as Dictionary
			var text := SpeechText.clean(str(character.get("greeting", "")))
			if text == "":
				continue
			var inworld := SettingsStore.load_current().voice_engine == "inworld"
			planned.append({
				"text": text,
				"voice": str(InworldVoices.resolve(character).get("id", "")) if inworld else VoiceCast.voice_of(character),
				"style": InworldSteering.pack(character, str(character.get("starting_emotion", "neutral")), "", "", "", "STABLE") if inworld else VoiceCast.greeting_style(character),
			})
		return planned
	for agent in case_data.agents:
		if agent == null:
			continue
		var text := SpeechText.clean(agent.greeting)
		if text == "":
			continue
		planned.append({
			"text": text,
			"voice": VoiceCast.voice_for(agent),
			"style": "",
		})
	return planned


static func pin_keys(case_data) -> PackedStringArray:
	var keys := PackedStringArray()
	for job in jobs(case_data, true, true):
		if job is not Dictionary:
			continue
		var row := job as Dictionary
		keys.append(_pin_key(str(row.get("voice", "")), str(row.get("style", "")), str(row.get("text", ""))))
	if case_data is Dictionary:
		var rows: Array = (case_data as Dictionary).get("characters", []) if (case_data as Dictionary).get("characters") is Array else []
		for raw in rows:
			if raw is not Dictionary:
				continue
			var character := raw as Dictionary
			var inworld := SettingsStore.load_current().voice_engine == "inworld"
			var voice := str(InworldVoices.resolve(character).get("id", "")) if inworld else VoiceCast.voice_of(character)
			var filler_style := InworldSteering.pack_stable(voice) if inworld else ""
			for line in FillerBank.lines_for(character):
				var text := SpeechText.clean(line)
				if text == "":
					continue
				keys.append(_pin_key(voice, filler_style, text))
	return keys


static func _pin_key(voice: String, style: String, text: String) -> String:
	if style.begins_with("iw|"):
		return InworldTtsBackend._cache_key(text, voice, style)
	return TtsCache.key_for("", voice, style, text)
