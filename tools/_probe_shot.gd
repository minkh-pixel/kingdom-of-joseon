extends SceneTree
func _init() -> void:
	var scene: PackedScene = load("res://scenes/Main.tscn")
	var main: Node2D = scene.instantiate()
	root.add_child(main)
	await process_frame
	main.is_headless_test = false
	main.debug_mode = true
	main.game_started = true
	main.intro_active = false
	main.phase = main.Phase.DAY
	main.apply_debug_action("lineup_demo")
	for i in range(6):
		await process_frame
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png("/workspace/s33readwork/probe_shot.png")
	print("SHOT ", img.get_size(), " px=", img.get_pixel(640, 360))
	quit(0)
