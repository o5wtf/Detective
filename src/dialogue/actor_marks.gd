class_name ActorMarks
extends RefCounted
## Старые отметки актёра больше не пишут блокнот и не отдают улики.
## Показания, улики и признание решает отдельная проверка реплики.


static func apply(_rules: RulesEngine, _state: Dictionary, _character_id: String, _data: Dictionary) -> Dictionary:
	return {
		"added": [],
		"opened": [],
		"rejected": [],
		"feed": [],
		"pending": [],
	}
