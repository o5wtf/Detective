extends SceneTree


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var runner := load("res://tests/manual/deepseek_stage_probe_run.gd") as GDScript
	if runner == null:
		quit(1)
		return
	var instance: RefCounted = runner.new()
	var code: int = await instance.run(self, OS.get_cmdline_user_args())
	call_deferred("quit", code)
