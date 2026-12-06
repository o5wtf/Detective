class_name ModelCatalog
extends RefCounted
## Таблица моделей (ARCHITECTURE §3.2). Новая модель — строка здесь.
## Другой поставщик — новый разъём и строки, сессию хода не трогают.

const ROWS: Array[Dictionary] = [
	{
		"name": "deepseek-flash",
		"provider": "deepseek",
		"roles": ["actor", "judge", "summary", "check"],
		"audio_in": false,
		"json_schema": false,
		"stream": true,
		"thinking": [],
		"daily_limit": false,
		"languages": ["ru"],
	},
	{
		"name": "gemini-3.5-flash-lite",
		"provider": "gemini",
		"roles": ["actor", "judge", "summary", "stt", "editor"],
		"audio_in": true,
		"json_schema": true,
		"stream": true,
		"thinking": ["MINIMAL", "LOW"],
		"daily_limit": false,
		"languages": ["ru"],
	},
	{
		"name": "gemini-4-hydrogen",
		"provider": "gemini",
		"roles": ["editor"],
		"audio_in": false,
		"json_schema": true,
		"stream": true,
		"thinking": [],
		"daily_limit": false,
		"languages": ["ru"],
	},
	{
		"name": "gemini-3.8-flash-lite-tts",
		"provider": "gemini",
		"roles": ["tts"],
		"audio_in": false,
		"json_schema": false,
		"stream": true,
		"thinking": [],
		"daily_limit": true,
		"languages": ["ru"],
	},
	{
		"name": "gemini-3.8-flash-tts",
		"provider": "gemini",
		"roles": ["tts"],
		"audio_in": false,
		"json_schema": false,
		"stream": true,
		"thinking": [],
		"daily_limit": true,
		"languages": ["ru"],
	},
	{
		"name": "inworld/inworld-stt-1",
		"provider": "inworld",
		"roles": ["stt"],
		"audio_in": true,
		"json_schema": false,
		"stream": false,
		"thinking": [],
		"daily_limit": false,
		"languages": ["ru"],
	},
	{
		"name": "inworld-tts-2",
		"provider": "inworld",
		"roles": ["tts"],
		"audio_in": false,
		"json_schema": false,
		"stream": true,
		"thinking": [],
		"daily_limit": false,
		"languages": ["ru"],
	},
]


static func find(model: String) -> Dictionary:
	var name := model.strip_edges()
	for row in ROWS:
		if str(row.get("name", "")) == name:
			return row
	return {}


static func provider_of(model: String) -> String:
	return str(find(model).get("provider", ""))


static func supports(model: String, feature: String) -> bool:
	var row := find(model)
	if row.is_empty():
		return false
	return bool(row.get(feature, false))


static func roles_of(model: String) -> Array:
	var roles = find(model).get("roles", [])
	return (roles as Array).duplicate() if roles is Array else []
