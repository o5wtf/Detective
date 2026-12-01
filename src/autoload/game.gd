extends Node
## Каркас v2: настройки, ключ, журнал ошибок. Партия и правила — шаги 2–6.
## Сигналы реплики оставлены: озвучка на них подписана и заговорит, когда вернётся ход.

signal agent_replied(agent_id: String, text: String, remark: String)
signal case_opened
signal llm_error(kind: String, message: String)

var case_data = null
var state = null
var speech_style: String = ""
var speech_line: String = ""
var is_busy: bool = false


func _ready() -> void:
	ErrorLog.install()
	LLMConfig.load_settings()
