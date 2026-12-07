class_name SttFactory
extends RefCounted
## Живой путь — Inworld.


static func create() -> SttBackend:
	return InworldStt.new()
