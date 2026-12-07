extends SceneTree


func _initialize() -> void:
	call_deferred("_prepare")


func _prepare() -> void:
	var script := load("res://tests/manual/pronunciation_probe_payloads.gd") as GDScript
	var args := OS.get_cmdline_user_args()
	if script == null or args.size() != 1:
		quit(1)
		return
	var file := FileAccess.open(args[0], FileAccess.WRITE)
	if file == null:
		quit(1)
		return
	file.store_string(JSON.stringify(script.new().payloads()))
	file.close()
	quit(0)
