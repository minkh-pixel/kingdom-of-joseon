extends SceneTree

var main: Node2D
const OUT := "/workspace/kingdom-of-joseon-screenshots/sprint33-readability/"

func _init() -> void:
	DisplayServer.window_set_size(Vector2i(1916, 960))
	var scene: PackedScene = load("res://scenes/Main.tscn")
	main = scene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	print("WINDOW ", DisplayServer.window_get_size(), " VP ", root.get_viewport().get_visible_rect().size)
	main.is_headless_test = false
	main.debug_mode = false
	main.start_new_game()
	if main.intro_active:
		main.skip_intro()
	main._hide_overlays()
	main.intro_active = false
	main.game_started = true
	main.banner_override_timer = 0.0
	main.banner_override_text = ""
	await settle(1.0)
	await shot("after-01-day-town")

	# day forest (peddler teleport)
	dbg("peddler")
	await settle(0.6)
	await shot("after-02-day-forest")

	# day gate (squad attack demo)
	dbg("gate_squad_demo")
	await settle(2.4)
	await shot("after-03-day-gate")

	# night gate
	dbg("night")
	await settle(0.8)
	await shot("after-04-night-gate")

	# night town
	dbg("day")
	await settle(0.2)
	dbg("town")
	await settle(0.4)
	main.banner_override_timer = 0.0
	main.banner_override_text = ""
	dbg("night")
	await settle(0.8)
	await shot("after-05-night-town")

	# night forest
	dbg("day")
	await settle(0.2)
	dbg("peddler")
	await settle(0.5)
	main.banner_override_timer = 0.0
	main.banner_override_text = ""
	dbg("night")
	await settle(0.8)
	await shot("after-06-night-forest")

	# lineup (day / night)
	dbg("day")
	await settle(0.2)
	dbg("lineup_demo")
	await settle(3.2)
	main.banner_override_timer = 0.0
	main.banner_override_text = ""
	await shot("after-07-lineup-day")
	dbg("night")
	await settle(0.9)
	await shot("after-08-lineup-night")
	print("ALL SHOTS DONE")
	quit(0)

func dbg(action: String) -> void:
	main.debug_mode = true
	main.apply_debug_action(action)
	main.debug_mode = false
	if main.cam != null:
		main.cam.position.x = main.king_x
		main.cam.reset_smoothing()
	main.queue_redraw()

func settle(sec: float) -> void:
	await create_timer(sec).timeout
	if main.cam != null:
		main.cam.position.x = main.king_x
		main.cam.reset_smoothing()

func shot(nm: String) -> void:
	main.queue_redraw()
	await process_frame
	main.queue_redraw()
	await process_frame
	await process_frame
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png(OUT + nm + ".png")
	print("SHOT ", nm, " ", img.get_size())
