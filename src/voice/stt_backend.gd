class_name SttBackend
extends Node
## Расшифровка речи. Реализация подменяется, ход игры её не выбирает.


func transcribe(_wav: PackedByteArray) -> Dictionary:
	return {"ok": false, "text": "", "error": "offline", "usage": {}}


func start_listen(_timing_id: String) -> void:
	pass


func push_audio(_pcm: PackedByteArray) -> void:
	pass


func finish_listen(wav: PackedByteArray) -> Dictionary:
	return await transcribe(wav)


func cancel_listen() -> void:
	pass
