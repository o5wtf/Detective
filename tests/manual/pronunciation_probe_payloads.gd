extends RefCounted
## Фиксированные фразы для слепой проверки. Имена здесь задают целевое произношение пилота.

const PAIRS := [
	["names_1", "Джо Мэлоун ждал Сеймура Пратта.", "Джо Мэло́ун ждал Се́ймура Пра́тта.", "names"],
	["names_2", "Я отнесла записку Мэлоуну и Пратту.", "Я отнесла записку Мэло́уну и Пра́тту.", "names"],
	["names_3", "Вивиан Лэйн передала пальто Агнес Макбрайд.", "Ви́виан Лэйн передала пальто А́гнес Макбра́йд.", "names"],
	["names_4", "Спросите у Вивиан и у Агнес, где пальто.", "Спросите у Ви́виан и у А́гнес, где пальто.", "names"],
	["lock", "На двери висел замок.", "На двери висел замо́к.", "homographs"],
	["castle", "На холме стоял старинный замок.", "На холме стоял старинный за́мок.", "homographs"],
	["flour", "На рукаве осталась мука.", "На рукаве осталась мука́.", "homographs"],
	["torment", "Для него это была настоящая мука.", "Для него это была настоящая му́ка.", "homographs"],
	["control_1", "Я открыл окно и сел у стола.", "Я открыл окно́ и сел у стола́.", "control"],
	["control_2", "Постойте, я ничего не слышала!", "Посто́йте, я ничего не слы́шала!", "control"],
]


func payloads() -> Dictionary:
	var case_data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://cases/blue_siren.json"))
	var trials := []
	for character: Dictionary in case_data.characters:
		var voice: String = InworldVoices.resolve(character).id
		for pair: Array in PAIRS:
			var style := InworldSteering.pack(character, "scared", "extreme", "trembling", "sigh", "CREATIVE") if pair[0] == "control_2" else InworldSteering.pack(character, "neutral", "", "", "", "BALANCED")
			var plan := InworldSteering.unpack(style)
			var trial := {"id": "%s-%s" % [voice, pair[0]], "plain_text": pair[1], "target": pair[2], "group": pair[3]}
			for variant in ["plain", "acute"]:
				var text := SpeechText.clean(pair[1] if variant == "plain" else pair[2])
				var spoken := InworldSteering.spoken_text(text, style)
				trial[variant] = JSON.parse_string(InworldTtsBackend.build_body(spoken, voice, plan.rate, plan.delivery, []))
			trials.append(trial)
	return {"url": InworldTtsBackend.URL, "trials": trials}
