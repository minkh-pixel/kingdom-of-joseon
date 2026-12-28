extends Node2D

## 킹덤오브조선 (Kingdom of Joseon) - Sprint 6 Readable Pixel-Art & Tap-to-Move Build
## Includes:
## - All Sprint 1-5 core mechanics (hunting, farming, General AI, Hidden Tree, Peddler, Officer Squad, Mounts)
## - Embedded OFL Korean font (NanumGothic) applied directly to all HUD controls & world nameplates
## - Screen-wide tap/click left/right of King to move + visual ripple/arrow indicator (button priority preserved)
## - Code-drawn Joseon pixel-art sprites, layered mountain backdrop, nameplates, and onboarding hints
## - Yeopjeon (엽전: brass coin with square center hole) visuals & terminology + large bottom-right drop button

const BalanceScript := preload("res://scripts/balance.gd")
const KOREAN_FONT: Font = preload("res://assets/fonts/NanumGothic-Regular.ttf")
const AUTOSAVE_PATH := "user://autosave.json"

enum Phase { DAY, DUSK_WARNING, NIGHT, DAWN_SUMMARY }
enum Job { VAGRANT, PEASANT, ARCHER, BUILDER, FARMER, OFFICER }
enum GeneralState { FOLLOW_KING, DEFEND_WEAK_WALL, WARN_IMPULSE, IMPULSE_CHASE }

signal game_over_triggered(day: int, reason: String)
signal phase_changed(new_phase: int, day: int)
signal autosaved(reason: String)

var balance: BalanceData
var is_headless_test := false
var autosave_events: Array[String] = []

# World config
var world_min_x := -1200.0
var world_max_x := 1200.0
var ground_y := 540.0
var left_portal_x := -1100.0
var right_portal_x := 1100.0

# Cycle state
var day := 1
var phase: Phase = Phase.DAY
var phase_timer := 0.0
var day_duration := 120.0
var dusk_warning_sec := 10.0
var night_duration := 90.0
var dawn_summary_sec := 4.0
var dusk_triggered_today := false
var last_dawn_summary := ""
var is_game_over := false
var game_over_reason := ""

# Night & economy stats
var night_dokkaebi_spawned := 0
var night_dokkaebi_defeated := 0
var night_coins_earned := 0
var total_hunt_coins := 0
var total_farm_coins := 0
var total_wildlife_hunted := 0

# King state
var king_x := 0.0
var king_facing := 1.0
var king_speed := 260.0
var king_coins := 8
var king_max_coins := 20
var king_jades := 0
var pouch_tier := 0
var pouch_capacity := 20
var vault_coins := 0
var vault_jades := 0
var vault_x := -75.0
var has_royal_seal := true # 어보 (옥새)
var has_protection_talisman := false # 1회 보호 부적
var royal_seal_dropped := false
var royal_seal_x := 0.0
var king_invuln := 0.0
var move_input_override := 0.0

# Touch / click anywhere relative to King
var pointer_held := false
var pointer_screen_pos := Vector2.ZERO
var pointer_dir := 0.0
var tap_nudge_timer := 0.0
var tap_nudge_dir := 0.0
var ripple_timer := 0.0
var ripple_world_pos := Vector2.ZERO
var ripple_dir := 0.0
var drop_fx_list: Array[Dictionary] = []
var drop_btn_held := false
var drop_hold_timer := 0.0
var has_moved_once := false
var has_dropped_once := false
var anim_time := 0.0

# Entities
var dropped_coins: Array[Dictionary] = []
var units: Array[Dictionary] = []
var wildlife: Array[Dictionary] = []
var dokkaebis: Array[Dictionary] = []
var walls: Array[Dictionary] = []
var towers: Array[Dictionary] = []
var shops: Array[Dictionary] = []
var farm_plots: Array[Dictionary] = []
var camps: Array[Dictionary] = []
var hidden_tree: Dictionary = {}
var general: Dictionary = {}
var peddler: Dictionary = {}
var last_peddler_result := ""
var portals: Array[Dictionary] = []
var current_mount := "horse"
var mount_stamina := 100.0
var mount_max_stamina := 100.0
var mount_stable_x := -150.0
var haetae_unlocked := false
var counter_wave_triggered_count := 0
var squad_order_active := false
var squad_target_portal_idx := 1

var wave_spawn_queue := 0
var wave_spawn_timer := 0.0
var camp_respawn_timer := 0.0
var wildlife_respawn_timer := 0.0

# Camera / UI
var cam: Camera2D
var hud_layer: CanvasLayer
var hud_label: Label
var status_label: Label
var banner_label: Label
var guide_label: Label
var btn_drop: Button
var coin_count_label: Label
var pouch_bar: ProgressBar


func _ready() -> void:
	balance = BalanceScript.load_from_file()
	_apply_balance()
	_init_world()
	if not is_headless_test:
		_setup_camera_and_hud()


func _apply_balance() -> void:
	world_min_x = float(balance.get_value("world", "min_x", world_min_x))
	world_max_x = float(balance.get_value("world", "max_x", world_max_x))
	ground_y = float(balance.get_value("world", "ground_y", ground_y))
	left_portal_x = float(balance.get_value("world", "left_portal_x", left_portal_x))
	right_portal_x = float(balance.get_value("world", "right_portal_x", right_portal_x))
	king_speed = float(balance.get_value("king", "speed", king_speed))
	king_coins = int(balance.get_value("king", "start_coins", king_coins))
	king_max_coins = int(balance.get_value("king", "max_coins", king_max_coins))
	day_duration = float(balance.get_value("cycle", "day_duration_sec", day_duration))
	dusk_warning_sec = float(balance.get_value("cycle", "dusk_warning_sec", dusk_warning_sec))
	night_duration = float(balance.get_value("cycle", "night_duration_sec", night_duration))


func _init_world() -> void:
	day = 1
	phase = Phase.DAY
	phase_timer = day_duration
	dusk_triggered_today = false
	last_dawn_summary = ""
	is_game_over = false
	game_over_reason = ""
	king_x = 0.0
	king_facing = 1.0
	king_coins = int(balance.get_value("king", "start_coins", 8))
	king_jades = 0
	pouch_tier = 0
	var caps: Array = balance.get_value("pouch", "capacities", [20, 30, 40])
	pouch_capacity = int(caps[0])
	king_max_coins = pouch_capacity
	vault_coins = 0
	vault_jades = 0
	vault_x = float(balance.get_value("pouch", "vault_x", -75.0))
	has_royal_seal = true
	has_protection_talisman = false
	royal_seal_dropped = false
	royal_seal_x = 0.0
	king_invuln = 0.0
	pointer_held = false
	pointer_dir = 0.0
	tap_nudge_timer = 0.0
	ripple_timer = 0.0
	drop_fx_list.clear()
	dropped_coins.clear()
	units.clear()
	wildlife.clear()
	dokkaebis.clear()
	autosave_events.clear()
	night_dokkaebi_spawned = 0
	night_dokkaebi_defeated = 0
	night_coins_earned = 0
	total_hunt_coins = 0
	total_farm_coins = 0
	total_wildlife_hunted = 0

	# Fixed-slot walls (흙더미 -> 나무 성벽 -> 석벽)
	walls = [
		{"id": "wall_L", "x": -340.0, "tier": 0, "hp": 0.0, "max_hp": 0.0, "coins": 0, "side": -1},
		{"id": "wall_R", "x": 340.0, "tier": 0, "hp": 0.0, "max_hp": 0.0, "coins": 0, "side": 1},
	]
	# Watchtowers (망루: 3)
	towers = [
		{"id": "tower_L", "x": -270.0, "tier": 0, "coins": 0, "side": -1},
		{"id": "tower_R", "x": 270.0, "tier": 0, "coins": 0, "side": 1},
	]
	# Tool shops (활 2, 망치 3, 낫 2)
	shops = [
		{"id": "shop_bow", "label": "활 상점(2)", "x": -110.0, "job": Job.ARCHER, "cost": int(balance.get_value("costs", "tool_bow", 2)), "stock": 0},
		{"id": "shop_hammer", "label": "망치 상점(3)", "x": 110.0, "job": Job.BUILDER, "cost": int(balance.get_value("costs", "tool_hammer", 3)), "stock": 0},
		{"id": "shop_scythe", "label": "낫 상점(2)", "x": 190.0, "job": Job.FARMER, "cost": int(balance.get_value("costs", "tool_scythe", 2)), "stock": 0},
	]
	# Farmlands (논: 건설 3, 수입 1/20s/칸)
	farm_plots = [
		{"x": -190.0, "side": -1, "built": false, "coins": 0},
		{"x": 450.0, "side": 1, "built": false, "coins": 0},
	]
	camps = [
		{"x": -700.0},
		{"x": 700.0},
	]
	# Portals (귀문) with HP & counterattack wave on destruction
	var p_hp := float(balance.get_value("portals", "hp", 60.0))
	portals = [
		{"id": "portal_L", "x": left_portal_x, "side": -1, "hp": p_hp, "max_hp": p_hp, "destroyed": false},
		{"id": "portal_R", "x": right_portal_x, "side": 1, "hp": p_hp, "max_hp": p_hp, "destroyed": false},
	]
	counter_wave_triggered_count = 0
	squad_order_active = false
	squad_target_portal_idx = 1

	# Mounts (기본 말 / 해태)
	mount_stable_x = float(balance.get_value("mounts", "stable_x", -150.0))
	current_mount = "horse"
	haetae_unlocked = false
	_apply_mount_stats("horse")

	# Hidden piece: Old Tree (고목)
	hidden_tree = {
		"id": "old_tree",
		"x": -820.0,
		"cost": int(balance.get_value("costs", "hidden_tree_cost", 3)),
		"coins": 0,
		"opened": false,
		"hint": "고목(3)",
	}
	# Gamble 1: Peddler's Bundle (보부상 봇짐)
	peddler = {
		"x": float(balance.get_value("peddler", "x", 520.0)),
		"cost": int(balance.get_value("peddler", "cost", 3)),
		"daily_limit": int(balance.get_value("peddler", "daily_limit", 3)),
		"cooldown_sec": float(balance.get_value("peddler", "cooldown_sec", 15.0)),
		"purchases_today": 0,
		"cooldown_left": 0.0,
		"total_opened": 0,
		"last_outcome": "",
	}
	last_peddler_result = ""
	# General AI: 궁장 (Master Archer)
	general = {
		"name": str(balance.get_value("general", "name", "궁장")),
		"x": -48.0,
		"state": GeneralState.FOLLOW_KING,
		"bubble": "",
		"state_timer": 0.0,
		"attack_timer": 0.0,
		"target_wall_idx": -1,
		"chase_dir": 1.0,
		"impulse_triggered": false,
	}

	# Starter units
	_spawn_unit(Job.VAGRANT, -690.0)
	_spawn_unit(Job.VAGRANT, 690.0)
	_spawn_unit(Job.VAGRANT, -520.0)
	_spawn_unit(Job.ARCHER, -60.0)
	_spawn_unit(Job.BUILDER, 60.0)

	# Starter wildlife entities (토끼 1, 사슴 3)
	_spawn_wildlife("rabbit", -430.0)
	_spawn_wildlife("rabbit", 420.0)
	_spawn_wildlife("deer", 560.0)


func _create_yeopjeon_icon_texture() -> ImageTexture:
	# 24x24 pixel-art brass yeopjeon with a square hole in the center
	var img := Image.create(24, 24, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var center := Vector2(11.5, 11.5)
	for y in range(24):
		for x in range(24):
			var d := Vector2(x, y).distance_to(center)
			var dx := absf(x - center.x)
			var dy := absf(y - center.y)
			if dx <= 2.6 and dy <= 2.6:
				continue # square hole
			if d <= 10.5:
				if d >= 9.0:
					img.set_pixel(x, y, Color(0.55, 0.36, 0.08)) # dark rim
				elif dx <= 3.8 and dy <= 3.8:
					img.set_pixel(x, y, Color(0.65, 0.45, 0.12)) # inner bevel
				elif x < 12 and y < 12:
					img.set_pixel(x, y, Color(1.0, 0.88, 0.35)) # highlight
				else:
					img.set_pixel(x, y, Color(0.88, 0.68, 0.18)) # brass body
	return ImageTexture.create_from_image(img)


func _setup_camera_and_hud() -> void:
	ThemeDB.fallback_font = KOREAN_FONT
	cam = Camera2D.new()
	cam.position = Vector2(king_x, 360.0)
	add_child(cam)

	hud_layer = CanvasLayer.new()
	add_child(hud_layer)

	# Top-left HUD backdrop for high contrast
	var top_bg := ColorRect.new()
	top_bg.position = Vector2(12, 10)
	top_bg.size = Vector2(690, 68)
	top_bg.color = Color(0.06, 0.07, 0.10, 0.65)
	hud_layer.add_child(top_bg)

	hud_label = Label.new()
	hud_label.position = Vector2(22, 14)
	hud_label.add_theme_font_override("font", KOREAN_FONT)
	hud_label.add_theme_font_size_override("font_size", 21)
	hud_label.add_theme_color_override("font_color", Color(1.0, 0.96, 0.86))
	hud_layer.add_child(hud_label)

	status_label = Label.new()
	status_label.position = Vector2(22, 46)
	status_label.add_theme_font_override("font", KOREAN_FONT)
	status_label.add_theme_font_size_override("font_size", 16)
	status_label.add_theme_color_override("font_color", Color(0.88, 0.90, 0.94))
	hud_layer.add_child(status_label)

	# Clear onboarding goal & controls hint (center-top)
	guide_label = Label.new()
	guide_label.position = Vector2(280, 92)
	guide_label.size = Vector2(720, 56)
	guide_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	guide_label.add_theme_font_override("font", KOREAN_FONT)
	guide_label.add_theme_font_size_override("font_size", 18)
	guide_label.add_theme_color_override("font_color", Color(1.0, 0.94, 0.72))
	guide_label.add_theme_color_override("font_outline_color", Color(0.08, 0.06, 0.04, 0.9))
	guide_label.add_theme_constant_override("outline_size", 4)
	hud_layer.add_child(guide_label)

	banner_label = Label.new()
	banner_label.position = Vector2(280, 152)
	banner_label.size = Vector2(720, 38)
	banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_label.add_theme_font_override("font", KOREAN_FONT)
	banner_label.add_theme_font_size_override("font_size", 22)
	banner_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.45))
	banner_label.add_theme_color_override("font_outline_color", Color(0.08, 0.06, 0.04, 0.9))
	banner_label.add_theme_constant_override("outline_size", 4)
	hud_layer.add_child(banner_label)

	# Prominent Top-Right Yeopjeon Counter + Pouch Fill Bar (designed for seq 49 compatibility)
	var coin_bg := Panel.new()
	coin_bg.anchor_left = 1.0
	coin_bg.anchor_right = 1.0
	coin_bg.offset_left = -210
	coin_bg.offset_right = -16
	coin_bg.offset_top = 12
	coin_bg.offset_bottom = 86
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(0.10, 0.09, 0.06, 0.85)
	csb.border_width_left = 2
	csb.border_width_right = 2
	csb.border_width_top = 2
	csb.border_width_bottom = 2
	csb.border_color = Color(0.95, 0.78, 0.28)
	csb.corner_radius_top_left = 12
	csb.corner_radius_top_right = 12
	csb.corner_radius_bottom_left = 12
	csb.corner_radius_bottom_right = 12
	coin_bg.add_theme_stylebox_override("panel", csb)
	hud_layer.add_child(coin_bg)

	var coin_icon := TextureRect.new()
	coin_icon.texture = _create_yeopjeon_icon_texture()
	coin_icon.position = Vector2(14, 12)
	coin_icon.size = Vector2(30, 30)
	coin_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	coin_bg.add_child(coin_icon)

	coin_count_label = Label.new()
	coin_count_label.position = Vector2(52, 8)
	coin_count_label.size = Vector2(130, 36)
	coin_count_label.add_theme_font_override("font", KOREAN_FONT)
	coin_count_label.add_theme_font_size_override("font_size", 28)
	coin_count_label.add_theme_color_override("font_color", Color(1.0, 0.90, 0.36))
	coin_bg.add_child(coin_count_label)

	pouch_bar = ProgressBar.new()
	pouch_bar.position = Vector2(14, 48)
	pouch_bar.size = Vector2(166, 16)
	pouch_bar.min_value = 0
	pouch_bar.max_value = king_max_coins
	pouch_bar.show_percentage = false
	coin_bg.add_child(pouch_bar)

	# Large thumb-friendly Yeopjeon drop button at BOTTOM-RIGHT (supports HOLD to drop one-by-one)
	btn_drop = Button.new()
	btn_drop.text = " 엽전 떨어뜨리기"
	btn_drop.icon = _create_yeopjeon_icon_texture()
	btn_drop.anchor_left = 1.0
	btn_drop.anchor_right = 1.0
	btn_drop.anchor_top = 1.0
	btn_drop.anchor_bottom = 1.0
	btn_drop.offset_left = -280
	btn_drop.offset_right = -24
	btn_drop.offset_top = -124
	btn_drop.offset_bottom = -24
	btn_drop.add_theme_font_override("font", KOREAN_FONT)
	btn_drop.add_theme_font_size_override("font_size", 22)

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.22, 0.17, 0.10, 0.92)
	sb.border_width_left = 3
	sb.border_width_right = 3
	sb.border_width_top = 3
	sb.border_width_bottom = 3
	sb.border_color = Color(0.95, 0.78, 0.28)
	sb.corner_radius_top_left = 16
	sb.corner_radius_top_right = 16
	sb.corner_radius_bottom_left = 16
	sb.corner_radius_bottom_right = 16
	btn_drop.add_theme_stylebox_override("normal", sb)
	var sb_press := sb.duplicate()
	sb_press.bg_color = Color(0.38, 0.29, 0.14, 0.98)
	btn_drop.add_theme_stylebox_override("pressed", sb_press)
	btn_drop.add_theme_stylebox_override("hover", sb_press)

	btn_drop.button_down.connect(func() -> void:
		drop_btn_held = true
		drop_hold_timer = 0.28
		drop_coin()
	)
	btn_drop.button_up.connect(func() -> void:
		drop_btn_held = false
		drop_hold_timer = 0.0
	)
	hud_layer.add_child(btn_drop)


func _process(delta: float) -> void:
	if is_headless_test:
		return
	anim_time += delta
	step_simulation(delta)
	if cam != null:
		cam.position = Vector2(lerpf(cam.position.x, king_x, minf(1.0, delta * 6.0)), 360.0)
	_update_hud()
	queue_redraw()


func _is_point_on_drop_button(screen_pos: Vector2) -> bool:
	if btn_drop == null or not btn_drop.visible:
		return false
	return btn_drop.get_global_rect().has_point(screen_pos)


func handle_world_pointer_press(screen_pos: Vector2, king_screen_x: float) -> bool:
	# Drop button takes priority and never triggers movement
	if _is_point_on_drop_button(screen_pos):
		return false
	var dir := -1.0 if screen_pos.x < king_screen_x else 1.0
	pointer_held = true
	pointer_screen_pos = screen_pos
	pointer_dir = dir
	tap_nudge_dir = dir
	tap_nudge_timer = 0.22
	ripple_timer = 0.55
	ripple_dir = dir
	var vp_w := get_viewport_rect().size.x if (not is_headless_test and get_viewport() != null) else 1280.0
	var cam_x := cam.position.x if cam != null else king_x
	ripple_world_pos = Vector2(cam_x + (screen_pos.x - vp_w * 0.5), clampf(screen_pos.y, 120.0, ground_y - 20.0))
	has_moved_once = true
	return true


func handle_world_pointer_release() -> void:
	pointer_held = false
	pointer_dir = 0.0


func _get_king_screen_x() -> float:
	if cam == null or get_viewport() == null:
		return 640.0
	return get_viewport_rect().size.x * 0.5 + (king_x - cam.position.x)


func _unhandled_input(event: InputEvent) -> void:
	if is_game_over:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_SPACE, KEY_DOWN, KEY_S]:
			drop_coin()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			handle_world_pointer_press(event.position, _get_king_screen_x())
		else:
			handle_world_pointer_release()
	elif event is InputEventMouseMotion and pointer_held:
		pointer_screen_pos = event.position
		pointer_dir = -1.0 if event.position.x < _get_king_screen_x() else 1.0
	elif event is InputEventScreenTouch:
		if event.pressed:
			handle_world_pointer_press(event.position, _get_king_screen_x())
		else:
			handle_world_pointer_release()
	elif event is InputEventScreenDrag and pointer_held:
		pointer_screen_pos = event.position
		pointer_dir = -1.0 if event.position.x < _get_king_screen_x() else 1.0


func _get_move_axis() -> float:
	if absf(move_input_override) > 0.01:
		return clampf(move_input_override, -1.0, 1.0)
	var axis := 0.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		axis -= 1.0
		has_moved_once = true
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		axis += 1.0
		has_moved_once = true
	if absf(axis) < 0.01:
		if pointer_held:
			axis = pointer_dir
		elif tap_nudge_timer > 0.0:
			axis = tap_nudge_dir
	return axis


func step_simulation(delta: float) -> void:
	if is_game_over:
		return

	if king_invuln > 0.0:
		king_invuln = maxf(0.0, king_invuln - delta)
	if tap_nudge_timer > 0.0:
		tap_nudge_timer = maxf(0.0, tap_nudge_timer - delta)
	if ripple_timer > 0.0:
		ripple_timer = maxf(0.0, ripple_timer - delta)
	if drop_btn_held:
		drop_hold_timer -= delta
		if drop_hold_timer <= 0.0:
			drop_hold_timer = 0.28
			drop_coin()

	for i in range(drop_fx_list.size() - 1, -1, -1):
		drop_fx_list[i]["age"] = float(drop_fx_list[i]["age"]) + delta
		if float(drop_fx_list[i]["age"]) > 0.65:
			drop_fx_list.remove_at(i)

	# 1. King movement
	var axis := _get_move_axis()
	if absf(axis) > 0.01:
		king_facing = signf(axis)
		king_x = clampf(king_x + axis * king_speed * delta, world_min_x + 40.0, world_max_x - 40.0)

	if royal_seal_dropped and absf(king_x - royal_seal_x) < 42.0:
		royal_seal_dropped = false
		has_royal_seal = true

	# 2. State machine
	phase_timer -= delta
	if phase == Phase.DAY and not dusk_triggered_today and phase_timer <= dusk_warning_sec:
		dusk_triggered_today = true
		phase = Phase.DUSK_WARNING
		phase_changed.emit(phase, day)
	elif phase_timer <= 0.0:
		if phase == Phase.DAY or phase == Phase.DUSK_WARNING:
			_enter_night()
		elif phase == Phase.NIGHT:
			_enter_dawn_summary()
		elif phase == Phase.DAWN_SUMMARY:
			_enter_day()

	# 3. Night wave spawning
	if phase == Phase.NIGHT:
		if wave_spawn_queue > 0:
			wave_spawn_timer -= delta
			if wave_spawn_timer <= 0.0:
				_spawn_dokkaebi(1 if wave_spawn_queue % 2 == 0 else -1)
				wave_spawn_queue -= 1
				night_dokkaebi_spawned += 1
				wave_spawn_timer = 1.6
		elif night_dokkaebi_spawned > 0 and dokkaebis.is_empty():
			_enter_dawn_summary()

	# 4. Dropped yeopjeon
	_update_dropped_coins(delta)

	# 5. Wildlife wander & respawn during daytime
	_update_wildlife(delta)

	# 6. Units AI
	_update_units(delta)

	# 7. General AI (궁장)
	_update_general(delta)

	# 8. Dokkaebi AI
	_update_dokkaebis(delta)

	# 8b. Peddler cooldown
	if float(peddler.get("cooldown_left", 0.0)) > 0.0:
		peddler["cooldown_left"] = maxf(0.0, float(peddler["cooldown_left"]) - delta)

	# 8c. Mount stamina regen
	mount_stamina = minf(mount_max_stamina, mount_stamina + 8.0 * delta)

	# 9. Camp vagrant respawn
	if phase == Phase.DAY or phase == Phase.DUSK_WARNING:
		camp_respawn_timer -= delta
		if camp_respawn_timer <= 0.0:
			camp_respawn_timer = 22.0
			if count_units(Job.VAGRANT) < 4:
				var camp: Dictionary = camps[day % camps.size()]
				_spawn_unit(Job.VAGRANT, float(camp["x"]))


func get_dokkaebi_speed() -> float:
	var ratio := float(balance.get_value("dokkaebi", "speed_ratio_to_king", 0.6))
	return king_speed * ratio


func get_wave_count_for_day(d: int) -> int:
	var base_cnt := int(balance.get_value("dokkaebi", "base_wave_count", 2))
	var growth := int(balance.get_value("dokkaebi", "wave_growth_per_day", 2))
	var cap := int(balance.get_value("dokkaebi", "wave_cap", 20))
	return mini(cap, base_cnt + (d - 1) * growth)


func drop_coin() -> bool:
	if is_game_over or king_coins <= 0:
		return false
	king_coins -= 1
	has_dropped_once = true
	drop_fx_list.append({"x": king_x, "age": 0.0})
	dropped_coins.append({"x": king_x, "age": 0.0, "claimed": false})
	_resolve_coin_interaction(dropped_coins.size() - 1)
	return true


func _resolve_coin_interaction(idx: int) -> void:
	if idx < 0 or idx >= dropped_coins.size():
		return
	var coin: Dictionary = dropped_coins[idx]
	if coin.get("claimed", false):
		return
	var cx: float = float(coin["x"])

	# Hidden piece: Old Tree (고목)
	if not hidden_tree.get("opened", false) and absf(float(hidden_tree["x"]) - cx) <= 60.0:
		hidden_tree["coins"] = int(hidden_tree["coins"]) + 1
		coin["claimed"] = true
		if int(hidden_tree["coins"]) >= int(hidden_tree["cost"]):
			hidden_tree["opened"] = true
			has_protection_talisman = true
			_autosave("hidden_old_tree_opened")
		return

	# Recruit vagrant
	for u in units:
		if int(u["job"]) == Job.VAGRANT and absf(float(u["x"]) - cx) <= 70.0:
			u["job"] = Job.PEASANT
			u["home_x"] = 0.0
			coin["claimed"] = true
			return

	# Buy tool at shop
	for shop in shops:
		if absf(float(shop["x"]) - cx) <= 50.0:
			shop["stock"] = int(shop["stock"]) + 1
			coin["claimed"] = true
			_assign_shop_tools()
			return

	# Upgrade wall
	for w in walls:
		if absf(float(w["x"]) - cx) <= 55.0:
			var tier := int(w["tier"])
			if tier < 3:
				var next_cost := _get_wall_upgrade_cost(tier + 1)
				w["coins"] = int(w["coins"]) + 1
				coin["claimed"] = true
				if int(w["coins"]) >= next_cost:
					w["coins"] = 0
					w["tier"] = tier + 1
					var hp_arr: Array = balance.get_value("walls", "hp_by_tier", [0, 30, 70, 140])
					w["max_hp"] = float(hp_arr[tier + 1])
					w["hp"] = float(w["max_hp"])
					_autosave("build_wall_%s_t%d" % [w["id"], int(w["tier"])])
				return

	# Upgrade tower
	for t in towers:
		if absf(float(t["x"]) - cx) <= 50.0 and int(t["tier"]) < 1:
			t["coins"] = int(t["coins"]) + 1
			coin["claimed"] = true
			if int(t["coins"]) >= int(balance.get_value("costs", "tower_tier_1", 3)):
				t["coins"] = 0
				t["tier"] = 1
				_autosave("build_tower_%s" % t["id"])
			return

	# Build farm plot (논: cost 3)
	for fp in farm_plots:
		if not fp.get("built", false) and absf(float(fp["x"]) - cx) <= 50.0:
			fp["coins"] = int(fp["coins"]) + 1
			coin["claimed"] = true
			if int(fp["coins"]) >= int(balance.get_value("costs", "farm_plot", 3)):
				fp["coins"] = 0
				fp["built"] = true
				_autosave("build_farm")
			return


func can_buy_peddler_bundle() -> bool:
	if is_game_over:
		return false
	if int(peddler.get("purchases_today", 0)) >= int(peddler.get("daily_limit", 3)):
		return false
	if float(peddler.get("cooldown_left", 0.0)) > 0.0:
		return false
	if king_coins < int(peddler.get("cost", 3)):
		return false
	return true


func open_peddler_bundle(forced_outcome_id: String = "") -> Dictionary:
	if not can_buy_peddler_bundle():
		return {"ok": false, "reason": "limit_cooldown_or_insufficient_coins"}
	var cost := int(peddler.get("cost", 3))
	king_coins -= cost
	peddler["purchases_today"] = int(peddler["purchases_today"]) + 1
	peddler["total_opened"] = int(peddler["total_opened"]) + 1
	peddler["cooldown_left"] = float(peddler.get("cooldown_sec", 15.0))

	var table: Array = balance.get_value("peddler", "loot_table", [])
	var chosen: Dictionary = {}
	if forced_outcome_id != "":
		for entry in table:
			if str(entry["id"]) == forced_outcome_id:
				chosen = entry
				break
	if chosen.is_empty():
		var total_w := 0
		for entry in table:
			total_w += int(entry["weight"])
		var roll := randi_range(1, maxi(1, total_w))
		var acc := 0
		for entry in table:
			acc += int(entry["weight"])
			if roll <= acc:
				chosen = entry
				break
	if chosen.is_empty():
		chosen = {"id": "dud_dokkaebi", "label": "꽝(도깨비 출현)", "weight": 20, "coin_value": 0}

	var oid := str(chosen["id"])
	match oid:
		"dud_dokkaebi":
			dokkaebis.append({
				"side": 1,
				"x": float(peddler["x"]) + 60.0,
				"hp": 2.0,
				"max_hp": 2.0,
				"attack_timer": 0.5,
				"from_peddler": true,
			})
		"small_coins":
			king_coins = mini(king_max_coins, king_coins + 2)
		"big_coins":
			king_coins = mini(king_max_coins, king_coins + 4)
		"talisman":
			has_protection_talisman = true
		"jackpot_coins":
			king_coins = mini(king_max_coins, king_coins + 5)

	peddler["last_outcome"] = oid
	last_peddler_result = "보부상 봇짐: %s" % str(chosen.get("label", oid))
	return {"ok": true, "outcome": chosen}


func get_peddler_expected_value() -> float:
	var table: Array = balance.get_value("peddler", "loot_table", [])
	var total_w := 0.0
	var weighted_sum := 0.0
	for entry in table:
		var w := float(entry.get("weight", 0))
		total_w += w
		weighted_sum += w * float(entry.get("coin_value", 0))
	if total_w <= 0.0:
		return 0.0
	return weighted_sum / total_w


func promote_officer() -> bool:
	var cost := int(balance.get_value("costs", "promote_officer", 4))
	if king_coins < cost:
		return false
	var archer_idx := _find_closest_unit(king_x, Job.ARCHER)
	if archer_idx == -1:
		return false
	king_coins -= cost
	units[archer_idx]["job"] = Job.OFFICER
	units[archer_idx]["attack_timer"] = 0.0
	_autosave("promote_officer")
	return true


func command_squad_attack_portal(portal_idx: int) -> bool:
	if portal_idx < 0 or portal_idx >= portals.size():
		return false
	if portals[portal_idx].get("destroyed", false):
		return false
	if count_units(Job.OFFICER) <= 0:
		return false
	squad_target_portal_idx = portal_idx
	squad_order_active = true
	return true


func damage_portal(portal_idx: int, dmg: float) -> void:
	if portal_idx < 0 or portal_idx >= portals.size():
		return
	var p: Dictionary = portals[portal_idx]
	if p.get("destroyed", false):
		return
	p["hp"] = maxf(0.0, float(p["hp"]) - dmg)
	if float(p["hp"]) <= 0.0:
		p["destroyed"] = true
		squad_order_active = false
		_trigger_counter_wave(int(p["side"]))
		_autosave("portal_destroyed_%s" % str(p["id"]))


func _trigger_counter_wave(side: int) -> void:
	var cnt := int(balance.get_value("portals", "counter_wave_count", 3))
	counter_wave_triggered_count += 1
	for _i in range(cnt):
		_spawn_dokkaebi(side)


func _apply_mount_stats(mount_id: String) -> void:
	var mounts_cfg: Dictionary = balance.data.get("mounts", {})
	var m: Dictionary = mounts_cfg.get(mount_id, {})
	current_mount = mount_id
	king_speed = float(m.get("speed", 260.0))
	mount_max_stamina = float(m.get("max_stamina", 100.0))
	mount_stamina = mount_max_stamina


func switch_mount(mount_id: String) -> bool:
	if mount_id == "horse":
		_apply_mount_stats("horse")
		return true
	if mount_id == "haetae":
		if not haetae_unlocked:
			var cost := int(balance.get_value("costs", "mount_haetae", 4))
			if king_coins < cost:
				return false
			king_coins -= cost
			haetae_unlocked = true
			_autosave("unlock_haetae")
		_apply_mount_stats("haetae")
		return true
	return false


func use_mount_special() -> Dictionary:
	if current_mount == "haetae":
		if mount_stamina < 30.0:
			return {"ok": false, "reason": "low_stamina"}
		mount_stamina -= 30.0
		var rng := float(balance.data.get("mounts", {}).get("haetae", {}).get("special_range", 200.0))
		var dmg := float(balance.data.get("mounts", {}).get("haetae", {}).get("special_damage", 2.0))
		var hits := 0
		for i in range(dokkaebis.size() - 1, -1, -1):
			if absf(float(dokkaebis[i]["x"]) - king_x) <= rng:
				dokkaebis[i]["hp"] = float(dokkaebis[i]["hp"]) - dmg
				hits += 1
				if float(dokkaebis[i]["hp"]) <= 0.0:
					dokkaebis.remove_at(i)
		return {"ok": true, "special": "화염 포효", "hits": hits}
	if mount_stamina < 20.0:
		return {"ok": false, "reason": "low_stamina"}
	mount_stamina -= 20.0
	king_x = clampf(king_x + king_facing * 90.0, world_min_x + 40.0, world_max_x - 40.0)
	return {"ok": true, "special": "질주"}


func _get_wall_upgrade_cost(target_tier: int) -> int:
	match target_tier:
		1: return int(balance.get_value("costs", "wall_tier_1", 1))
		2: return int(balance.get_value("costs", "wall_tier_2", 3))
		3: return int(balance.get_value("costs", "wall_tier_3", 6))
	return 999


func get_pouch_used() -> int:
	var c_slots := int(balance.get_value("pouch", "coin_slots", 1))
	var j_slots := int(balance.get_value("pouch", "jade_slots", 3))
	return king_coins * c_slots + king_jades * j_slots


func get_pouch_free() -> int:
	return maxi(0, pouch_capacity - get_pouch_used())


func is_pouch_full() -> bool:
	return get_pouch_free() <= 0


func add_yeopjeon(amount: int) -> int:
	if amount <= 0:
		return 0
	var free := get_pouch_free()
	var added := mini(amount, free)
	king_coins += added
	return added


func add_jade(amount: int) -> bool:
	var min_day := int(balance.get_value("pouch", "jade_allowed_from_day", 2))
	if day < min_day:
		return false
	var j_slots := int(balance.get_value("pouch", "jade_slots", 3))
	if get_pouch_free() < amount * j_slots:
		return false
	king_jades += amount
	return true


func upgrade_pouch() -> bool:
	var caps: Array = balance.get_value("pouch", "capacities", [20, 30, 40])
	var costs: Array = balance.get_value("pouch", "upgrade_costs", [0, 6, 10])
	if pouch_tier + 1 >= caps.size():
		return false
	var cost := int(costs[pouch_tier + 1])
	if king_coins < cost:
		return false
	king_coins -= cost
	pouch_tier += 1
	pouch_capacity = int(caps[pouch_tier])
	king_max_coins = pouch_capacity
	_autosave("upgrade_pouch_t%d" % pouch_tier)
	return true


func deposit_jade_to_vault() -> bool:
	if king_jades <= 0:
		return false
	king_jades -= 1
	vault_jades += 1
	return true


func deposit_coin_to_vault(amount: int = 1) -> int:
	var moved := mini(amount, king_coins)
	king_coins -= moved
	vault_coins += moved
	return moved


func withdraw_coin_from_vault(amount: int = 1) -> int:
	var can_take := mini(amount, mini(vault_coins, get_pouch_free()))
	vault_coins -= can_take
	king_coins += can_take
	return can_take


func _update_dropped_coins(delta: float) -> void:
	var pickup_r := float(balance.get_value("king", "coin_pickup_radius", 44.0))
	for i in range(dropped_coins.size() - 1, -1, -1):
		var c: Dictionary = dropped_coins[i]
		c["age"] = float(c["age"]) + delta
		if not c.get("claimed", false):
			_resolve_coin_interaction(i)
		if c.get("claimed", false):
			dropped_coins.remove_at(i)
			continue
		if float(c["age"]) > 1.5 and absf(float(c["x"]) - king_x) <= pickup_r:
			# If pouch is full, leave yeopjeon on the ground!
			if add_yeopjeon(1) > 0:
				dropped_coins.remove_at(i)


func _spawn_wildlife(kind: String, x_pos: float) -> void:
	var is_deer := (kind == "deer")
	var hp := float(balance.get_value("units", "deer_hp", 3.0)) if is_deer else float(balance.get_value("units", "rabbit_hp", 1.5))
	var reward := int(balance.get_value("units", "deer_income", 3)) if is_deer else int(balance.get_value("units", "rabbit_income", 1))
	wildlife.append({
		"kind": kind,
		"x": x_pos,
		"home_x": x_pos,
		"hp": hp,
		"reward": reward,
		"dir": 1.0 if int(absf(x_pos)) % 2 == 0 else -1.0,
		"speed": 48.0 if is_deer else 34.0,
	})


func _update_wildlife(delta: float) -> void:
	if phase == Phase.DAY or phase == Phase.DUSK_WARNING:
		wildlife_respawn_timer -= delta
		if wildlife_respawn_timer <= 0.0:
			wildlife_respawn_timer = 18.0
			if wildlife.size() < 4:
				var kind := "deer" if (wildlife.size() % 2 == 1) else "rabbit"
				var x_pos := -460.0 if wildlife.size() % 2 == 0 else 480.0
				_spawn_wildlife(kind, x_pos)

	for w in wildlife:
		var wx := float(w["x"]) + float(w["dir"]) * float(w["speed"]) * delta
		if absf(wx - float(w["home_x"])) > 90.0:
			w["dir"] = -float(w["dir"])
		w["x"] = clampf(wx, world_min_x + 120.0, world_max_x - 120.0)


func _assign_shop_tools() -> void:
	for shop in shops:
		var cost := int(shop["cost"])
		while int(shop["stock"]) >= cost:
			var peasant_idx := _find_closest_unit(float(shop["x"]), Job.PEASANT)
			if peasant_idx == -1:
				break
			shop["stock"] = int(shop["stock"]) - cost
			units[peasant_idx]["job"] = int(shop["job"])
			units[peasant_idx]["work_timer"] = 2.0


func _find_closest_unit(x_pos: float, job_filter: int) -> int:
	var best_idx := -1
	var best_dist := INF
	for i in range(units.size()):
		if int(units[i]["job"]) == job_filter:
			var d := absf(float(units[i]["x"]) - x_pos)
			if d < best_dist:
				best_dist = d
				best_idx = i
	return best_idx


func _find_closest_wildlife(x_pos: float, max_dist: float) -> int:
	var best_idx := -1
	var best_d := max_dist
	for i in range(wildlife.size()):
		var d := absf(float(wildlife[i]["x"]) - x_pos)
		if d <= best_d:
			best_d = d
			best_idx = i
	return best_idx


func _update_units(delta: float) -> void:
	_assign_shop_tools()
	var speed := float(balance.get_value("units", "peasant_speed", 115.0))
	var archer_dmg := float(balance.get_value("units", "archer_attack_damage", 1.5))
	var archer_range := float(balance.get_value("units", "archer_attack_range", 220.0))
	var archer_cd := float(balance.get_value("units", "archer_attack_cooldown_sec", 1.1))
	var farm_income := int(balance.get_value("units", "farmer_income", 1))
	var farm_interval := float(balance.get_value("units", "farmer_interval_sec", 20.0))
	var repair_rate := float(balance.get_value("walls", "repair_per_sec", 4.0))
	var off_spd := float(balance.get_value("officer", "speed", 135.0))
	var off_dmg := float(balance.get_value("officer", "attack_damage", 3.0))
	var off_range := float(balance.get_value("officer", "attack_range", 180.0))
	var off_cd := float(balance.get_value("officer", "attack_cooldown_sec", 0.9))

	for i in range(units.size()):
		var u: Dictionary = units[i]
		var job := int(u["job"])
		var ux := float(u["x"])

		match job:
			Job.PEASANT:
				u["x"] = move_toward(ux, 0.0, speed * delta)
			Job.ARCHER:
				u["attack_timer"] = maxf(0.0, float(u["attack_timer"]) - delta)
				var enemy_idx := _find_closest_dokkaebi(ux, archer_range)
				if enemy_idx != -1:
					if float(u["attack_timer"]) <= 0.0:
						dokkaebis[enemy_idx]["hp"] = float(dokkaebis[enemy_idx]["hp"]) - archer_dmg
						u["attack_timer"] = archer_cd
						if float(dokkaebis[enemy_idx]["hp"]) <= 0.0:
							dokkaebis.remove_at(enemy_idx)
							night_dokkaebi_defeated += 1
							king_coins = mini(king_max_coins, king_coins + 1)
							night_coins_earned += 1
				elif phase == Phase.DAY or phase == Phase.DUSK_WARNING:
					var w_idx := _find_closest_wildlife(ux, 650.0)
					if w_idx != -1:
						var wx := float(wildlife[w_idx]["x"])
						var dist := absf(wx - ux)
						if dist <= archer_range:
							if float(u["attack_timer"]) <= 0.0:
								wildlife[w_idx]["hp"] = float(wildlife[w_idx]["hp"]) - archer_dmg
								u["attack_timer"] = archer_cd
								if float(wildlife[w_idx]["hp"]) <= 0.0:
									var reward := int(wildlife[w_idx]["reward"])
									wildlife.remove_at(w_idx)
									total_wildlife_hunted += 1
									total_hunt_coins += reward
									king_coins = mini(king_max_coins, king_coins + reward)
						else:
							u["x"] = move_toward(ux, wx, speed * 0.85 * delta)
					else:
						var side := -1.0 if i % 2 == 0 else 1.0
						u["x"] = move_toward(ux, side * 420.0, speed * 0.7 * delta)
				else:
					var def_x := -300.0 if i % 2 == 0 else 300.0
					u["x"] = move_toward(ux, def_x, speed * delta)
			Job.BUILDER:
				var damaged := _find_damaged_wall()
				if damaged != -1:
					var wx := float(walls[damaged]["x"])
					u["x"] = move_toward(ux, wx, speed * delta)
					if absf(float(u["x"]) - wx) < 35.0:
						walls[damaged]["hp"] = minf(float(walls[damaged]["max_hp"]), float(walls[damaged]["hp"]) + repair_rate * delta)
				else:
					u["x"] = move_toward(ux, 40.0, speed * 0.6 * delta)
			Job.FARMER:
				var built_plot: Dictionary = {}
				for fp in farm_plots:
					if fp.get("built", false):
						built_plot = fp
						break
				if not built_plot.is_empty() and (phase == Phase.DAY or phase == Phase.DUSK_WARNING):
					var px := float(built_plot["x"])
					u["x"] = move_toward(ux, px, speed * delta)
					if absf(float(u["x"]) - px) < 30.0:
						u["work_timer"] = float(u["work_timer"]) - delta
						if float(u["work_timer"]) <= 0.0:
							u["work_timer"] = farm_interval
							total_farm_coins += farm_income
							king_coins = mini(king_max_coins, king_coins + farm_income)
				else:
					u["x"] = move_toward(ux, 0.0, speed * delta)
			Job.OFFICER:
				u["attack_timer"] = maxf(0.0, float(u["attack_timer"]) - delta)
				if squad_order_active and squad_target_portal_idx >= 0 and squad_target_portal_idx < portals.size():
					var p: Dictionary = portals[squad_target_portal_idx]
					if not p.get("destroyed", false):
						var px := float(p["x"])
						var dist_p := absf(px - ux)
						if dist_p <= off_range:
							if float(u["attack_timer"]) <= 0.0:
								u["attack_timer"] = off_cd
								damage_portal(squad_target_portal_idx, off_dmg)
						else:
							u["x"] = move_toward(ux, px, off_spd * delta)
					else:
						squad_order_active = false
				else:
					u["x"] = move_toward(ux, 150.0, off_spd * delta)


func _find_weakest_wall_idx() -> int:
	var best_idx := 0
	var best_score := INF
	for i in range(walls.size()):
		var w: Dictionary = walls[i]
		var score := float(int(w["tier"])) * 100.0 + float(w["hp"])
		if score < best_score:
			best_score = score
			best_idx = i
	return best_idx


func trigger_general_impulse(chase_dir: float = 1.0) -> void:
	general["state"] = GeneralState.WARN_IMPULSE
	general["bubble"] = "앞장서겠소!"
	general["state_timer"] = float(balance.get_value("general", "impulse_warn_sec", 2.0))
	general["chase_dir"] = signf(chase_dir) if absf(chase_dir) > 0.01 else 1.0
	general["impulse_triggered"] = true


func _update_general(delta: float) -> void:
	var spd := float(balance.get_value("general", "speed", 185.0))
	var dmg := float(balance.get_value("general", "attack_damage", 2.5))
	var atk_range := float(balance.get_value("general", "attack_range", 260.0))
	var atk_cd := float(balance.get_value("general", "attack_cooldown_sec", 0.9))

	general["attack_timer"] = maxf(0.0, float(general["attack_timer"]) - delta)

	var gx := float(general["x"])
	var state := int(general["state"])

	match state:
		GeneralState.WARN_IMPULSE:
			general["state_timer"] = float(general["state_timer"]) - delta
			if float(general["state_timer"]) <= 0.0:
				general["state"] = GeneralState.IMPULSE_CHASE
				general["bubble"] = "돌격!"
				general["state_timer"] = float(balance.get_value("general", "impulse_chase_sec", 4.0))
		GeneralState.IMPULSE_CHASE:
			general["state_timer"] = float(general["state_timer"]) - delta
			gx = clampf(gx + float(general["chase_dir"]) * spd * 1.15 * delta, world_min_x + 80.0, world_max_x - 80.0)
			general["x"] = gx
			if float(general["state_timer"]) <= 0.0:
				general["bubble"] = ""
				general["state"] = GeneralState.DEFEND_WEAK_WALL if phase == Phase.NIGHT else GeneralState.FOLLOW_KING
		GeneralState.DEFEND_WEAK_WALL:
			if phase != Phase.NIGHT:
				general["state"] = GeneralState.FOLLOW_KING
				general["bubble"] = ""
			else:
				var wi := _find_weakest_wall_idx()
				general["target_wall_idx"] = wi
				var target_x := float(walls[wi]["x"]) * 0.85
				general["x"] = move_toward(gx, target_x, spd * delta)
				general["bubble"] = "약한 성벽 수비!"
				if not general.get("impulse_triggered", false) and _find_closest_dokkaebi(gx, 320.0) != -1:
					var e_idx := _find_closest_dokkaebi(gx, 320.0)
					trigger_general_impulse(signf(float(dokkaebis[e_idx]["x"]) - gx))
		GeneralState.FOLLOW_KING:
			if phase == Phase.NIGHT:
				general["state"] = GeneralState.DEFEND_WEAK_WALL
				general["target_wall_idx"] = _find_weakest_wall_idx()
			else:
				general["bubble"] = ""
				var follow_x := king_x - king_facing * 52.0
				general["x"] = move_toward(gx, follow_x, spd * delta)

	var target_e := _find_closest_dokkaebi(float(general["x"]), atk_range)
	if target_e != -1 and float(general["attack_timer"]) <= 0.0:
		dokkaebis[target_e]["hp"] = float(dokkaebis[target_e]["hp"]) - dmg
		general["attack_timer"] = atk_cd
		if float(dokkaebis[target_e]["hp"]) <= 0.0:
			dokkaebis.remove_at(target_e)
			night_dokkaebi_defeated += 1
			king_coins = mini(king_max_coins, king_coins + 1)
			night_coins_earned += 1


func _find_closest_dokkaebi(x_pos: float, max_dist: float) -> int:
	var best_idx := -1
	var best_d := max_dist
	for i in range(dokkaebis.size()):
		var d := absf(float(dokkaebis[i]["x"]) - x_pos)
		if d <= best_d:
			best_d = d
			best_idx = i
	return best_idx


func _find_damaged_wall() -> int:
	for i in range(walls.size()):
		if int(walls[i]["tier"]) > 0 and float(walls[i]["hp"]) < float(walls[i]["max_hp"]):
			return i
	return -1


func _update_dokkaebis(delta: float) -> void:
	var dmg := float(balance.get_value("dokkaebi", "attack_damage", 6))
	var cd := float(balance.get_value("dokkaebi", "attack_cooldown_sec", 1.1))
	var spd := get_dokkaebi_speed()

	for i in range(dokkaebis.size() - 1, -1, -1):
		var e: Dictionary = dokkaebis[i]
		e["attack_timer"] = maxf(0.0, float(e["attack_timer"]) - delta)
		var ex := float(e["x"])

		var blocked_wall := -1
		for wi in range(walls.size()):
			var w: Dictionary = walls[wi]
			if int(w["tier"]) > 0 and float(w["hp"]) > 0.0:
				var wx := float(w["x"])
				if absf(ex - wx) < 32.0 and signf(wx) == signf(ex):
					blocked_wall = wi
					break

		if blocked_wall != -1:
			if float(e["attack_timer"]) <= 0.0:
				e["attack_timer"] = cd
				walls[blocked_wall]["hp"] = maxf(0.0, float(walls[blocked_wall]["hp"]) - dmg)
				if float(walls[blocked_wall]["hp"]) <= 0.0:
					walls[blocked_wall]["tier"] = 0
					walls[blocked_wall]["max_hp"] = 0.0
			continue

		var target_x := royal_seal_x if royal_seal_dropped else king_x
		e["x"] = move_toward(ex, target_x, spd * delta)

		if royal_seal_dropped and absf(float(e["x"]) - royal_seal_x) < 28.0:
			_trigger_game_over("도깨비가 어보를 탈취했습니다.")
			return

		if absf(float(e["x"]) - king_x) < 28.0 and float(e["attack_timer"]) <= 0.0:
			e["attack_timer"] = cd
			damage_king()


func damage_king() -> void:
	if is_game_over or king_invuln > 0.0:
		return
	king_invuln = float(balance.get_value("king", "hit_invuln_sec", 1.0))
	if has_protection_talisman:
		has_protection_talisman = false
		return
	if king_coins > 0:
		var drop_cnt := mini(king_coins, int(balance.get_value("pouch", "hit_drop_coins", 2)))
		king_coins -= drop_cnt
		for di in range(drop_cnt):
			dropped_coins.append({"x": king_x + float(di) * 14.0 - 7.0, "age": 0.0, "claimed": false})
	elif has_royal_seal:
		has_royal_seal = false
		royal_seal_dropped = true
		royal_seal_x = king_x - king_facing * 24.0
	else:
		_trigger_game_over("어보를 잃은 상태에서 다시 피격당했습니다.")


func _trigger_game_over(reason: String) -> void:
	is_game_over = true
	game_over_reason = reason
	game_over_triggered.emit(day, reason)


func _enter_night() -> void:
	phase = Phase.NIGHT
	phase_timer = night_duration
	wave_spawn_queue = get_wave_count_for_day(day)
	wave_spawn_timer = 0.5
	night_dokkaebi_spawned = 0
	night_dokkaebi_defeated = 0
	night_coins_earned = 0
	general["impulse_triggered"] = false
	phase_changed.emit(phase, day)
	_autosave("night_start_d%d" % day)


func _enter_dawn_summary() -> void:
	phase = Phase.DAWN_SUMMARY
	phase_timer = dawn_summary_sec
	last_dawn_summary = "%d일차 밤 정산: 처치 %d/%d, 획득 +%d엽전, 잔여 %d엽전" % [
		day, night_dokkaebi_defeated, night_dokkaebi_spawned, night_coins_earned, king_coins
	]
	dokkaebis.clear()
	phase_changed.emit(phase, day)


func _enter_day() -> void:
	phase = Phase.DAY
	day += 1
	phase_timer = day_duration
	dusk_triggered_today = false
	peddler["purchases_today"] = 0
	phase_changed.emit(phase, day)
	_autosave("day_start_d%d" % day)


func _autosave(reason: String) -> void:
	autosave_events.append(reason)
	var payload := {
		"day": day,
		"phase": int(phase),
		"king_x": king_x,
		"king_coins": king_coins,
		"has_royal_seal": has_royal_seal,
		"has_protection_talisman": has_protection_talisman,
		"walls": walls,
		"towers": towers,
		"farm_plots": farm_plots,
		"hidden_tree_opened": hidden_tree.get("opened", false),
		"reason": reason,
	}
	var f := FileAccess.open(AUTOSAVE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(payload))
		f.close()
	autosaved.emit(reason)


func _spawn_unit(job: Job, x_pos: float) -> void:
	units.append({
		"job": job,
		"x": x_pos,
		"home_x": x_pos,
		"work_timer": 3.0,
		"attack_timer": 0.0,
	})


func _spawn_dokkaebi(side: int) -> void:
	var base_hp := float(balance.get_value("dokkaebi", "base_hp", 3))
	var per_day := float(balance.get_value("dokkaebi", "hp_per_day", 0))
	var hp := base_hp + float(day - 1) * per_day
	var spawn_x := left_portal_x if side < 0 else right_portal_x
	dokkaebis.append({
		"side": side,
		"x": spawn_x,
		"hp": hp,
		"max_hp": hp,
		"attack_timer": 0.0,
	})


func count_units(job_filter: int) -> int:
	var c := 0
	for u in units:
		if int(u["job"]) == job_filter:
			c += 1
	return c


func get_hud_summary_text() -> String:
	var p_str := "낮"
	match phase:
		Phase.DUSK_WARNING: p_str = "해질녘 (경고!)"
		Phase.NIGHT: p_str = "밤 (도깨비 습격)"
		Phase.DAWN_SUMMARY: p_str = "새벽 정산"
	var seal_str := "보유" if has_royal_seal else ("떨어짐!" if royal_seal_dropped else "상실")
	var tal_str := "보유" if has_protection_talisman else "없음"
	return "%d일차 · %s (남은 시간 %.0f초)  |  엽전: %d/%d  |  어보: %s  |  부적: %s" % [
		day, p_str, maxf(0.0, phase_timer), king_coins, king_max_coins, seal_str, tal_str
	]


func _update_hud() -> void:
	if hud_label == null:
		return
	hud_label.text = get_hud_summary_text()
	if coin_count_label != null:
		coin_count_label.text = "x %d" % king_coins if king_jades <= 0 else "x %d  옥%d" % [king_coins, king_jades]
	if pouch_bar != null:
		pouch_bar.max_value = pouch_capacity
		pouch_bar.value = get_pouch_used()
		pouch_bar.modulate = Color(1.0, 0.36, 0.32) if is_pouch_full() else Color(0.95, 0.80, 0.32)
	if is_game_over:
		status_label.text = "패배: %s" % game_over_reason
	else:
		status_label.text = "방랑자 %d | 백성 %d | 활잡이 %d | 목수 %d | 농민 %d | 무관 %d | 도깨비 %d" % [
			count_units(Job.VAGRANT),
			count_units(Job.PEASANT),
			count_units(Job.ARCHER),
			count_units(Job.BUILDER),
			count_units(Job.FARMER),
			count_units(Job.OFFICER),
			dokkaebis.size(),
		]
	if guide_label != null:
		if not has_moved_once:
			guide_label.text = "목표: 해가 지기 전에 성벽을 쌓고 백성을 모으세요\n조작: 왕 기준 좌우 아무 곳이나 눌러 이동 · 지점 앞에서 버튼 홀드로 엽전 투입"
		elif not has_dropped_once:
			guide_label.text = "지점 앞에서 오른쪽 아래 버튼을 누르고 있으면 엽전이 하나씩 떨어집니다"
		else:
			guide_label.text = ""
	if banner_label != null:
		if phase == Phase.DUSK_WARNING:
			banner_label.text = "곧 밤이 옵니다! 성벽과 활잡이를 점검하세요."
		elif phase == Phase.DAWN_SUMMARY:
			banner_label.text = last_dawn_summary
		elif str(general.get("bubble", "")) != "":
			banner_label.text = "[%s] %s" % [general["name"], general["bubble"]]
		else:
			banner_label.text = ""


# =========================================================
# Code-drawn Joseon Pixel-Art Rendering
# =========================================================
func _draw_nameplate(x: float, y: float, label: String, color: Color = Color(1, 1, 1)) -> void:
	var font_size := 13
	var txt_size := KOREAN_FONT.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var w := txt_size.x + 12.0
	draw_rect(Rect2(x - w * 0.5, y - 16, w, 19), Color(0.05, 0.06, 0.09, 0.72))
	draw_string(KOREAN_FONT, Vector2(x - txt_size.x * 0.5, y - 2), label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _draw_yeopjeon(pos: Vector2, r: float = 8.0) -> void:
	draw_circle(pos, r, Color(0.55, 0.36, 0.08))
	draw_circle(pos, r - 1.5, Color(0.96, 0.78, 0.22))
	var hs := maxf(2.0, r * 0.5)
	draw_rect(Rect2(pos.x - hs * 0.5, pos.y - hs * 0.5, hs, hs), Color(0.22, 0.16, 0.10))


func _draw_cost_pips(x: float, y: float, paid: int, total: int) -> void:
	if total <= 0:
		return
	var need := maxi(0, total - paid)
	var affordable := (king_coins >= need)
	var spacing := 14.0
	var start_x := x - float(total - 1) * spacing * 0.5
	for i in range(total):
		var px := start_x + float(i) * spacing
		if i < paid:
			_draw_yeopjeon(Vector2(px, y), 6.0)
		else:
			var ring_col := Color(0.96, 0.84, 0.32) if affordable else Color(0.96, 0.36, 0.36)
			draw_arc(Vector2(px, y), 5.5, 0.0, TAU, 12, ring_col, 2.0)
	if paid > 0 or absf(king_x - x) < 160.0:
		var prog_col := Color(1.0, 0.94, 0.55) if affordable else Color(1.0, 0.45, 0.45)
		_draw_nameplate(x, y - 10, "%d/%d" % [paid, total], prog_col)


func _draw() -> void:
	# 1. Sky gradient & celestial body
	var sky_top := Color(0.32, 0.50, 0.68)
	var sky_bot := Color(0.68, 0.78, 0.86)
	var mtn_far := Color(0.36, 0.46, 0.56)
	var mtn_near := Color(0.24, 0.35, 0.30)
	if phase == Phase.DUSK_WARNING:
		sky_top = Color(0.35, 0.22, 0.32)
		sky_bot = Color(0.88, 0.48, 0.26)
		mtn_far = Color(0.42, 0.25, 0.28)
		mtn_near = Color(0.25, 0.18, 0.18)
	elif phase == Phase.NIGHT:
		sky_top = Color(0.06, 0.08, 0.18)
		sky_bot = Color(0.16, 0.20, 0.34)
		mtn_far = Color(0.12, 0.15, 0.25)
		mtn_near = Color(0.09, 0.14, 0.16)
	elif phase == Phase.DAWN_SUMMARY:
		sky_top = Color(0.32, 0.32, 0.50)
		sky_bot = Color(0.86, 0.66, 0.56)
		mtn_far = Color(0.34, 0.32, 0.44)
		mtn_near = Color(0.22, 0.26, 0.28)

	# Sky bands (pixel-art horizontal banding)
	var bands := 6
	var band_h := (ground_y + 180.0) / float(bands)
	for b in range(bands):
		var t := float(b) / float(bands - 1)
		draw_rect(Rect2(world_min_x - 500, -180 + b * band_h, (world_max_x - world_min_x) + 1000, band_h + 2), sky_top.lerp(sky_bot, t))

	# Sun or Moon
	var cel_x := king_x * 0.15 + 260.0
	if phase == Phase.NIGHT:
		draw_circle(Vector2(cel_x, 120), 26, Color(0.96, 0.94, 0.78))
		draw_circle(Vector2(cel_x + 10, 114), 22, sky_top.lerp(sky_bot, 0.35))
	else:
		draw_circle(Vector2(cel_x, 130), 30, Color(1.0, 0.90, 0.52, 0.35))
		draw_circle(Vector2(cel_x, 130), 20, Color(1.0, 0.94, 0.68))

	# Layered Joseon mountains
	for mx in range(-1400, 1600, 260):
		var h := 130.0 + float((abs(mx) * 3) % 70)
		draw_colored_polygon(PackedVector2Array([
			Vector2(mx - 170, ground_y),
			Vector2(mx, ground_y - h),
			Vector2(mx + 170, ground_y),
		]), mtn_far)
	for mx in range(-1350, 1550, 190):
		var h := 68.0 + float((abs(mx) * 5) % 45)
		draw_colored_polygon(PackedVector2Array([
			Vector2(mx - 125, ground_y),
			Vector2(mx, ground_y - h),
			Vector2(mx + 125, ground_y),
		]), mtn_near)

	# Ground grass & soil strata
	draw_rect(Rect2(world_min_x - 500, ground_y, (world_max_x - world_min_x) + 1000, 18), Color(0.28, 0.46, 0.22))
	draw_rect(Rect2(world_min_x - 500, ground_y + 18, (world_max_x - world_min_x) + 1000, 32), Color(0.32, 0.24, 0.16))
	draw_rect(Rect2(world_min_x - 500, ground_y + 50, (world_max_x - world_min_x) + 1000, 280), Color(0.20, 0.16, 0.12))

	# 2. Portals (귀문)
	for p in portals:
		var px := float(p["x"])
		if p.get("destroyed", false):
			draw_rect(Rect2(px - 22, ground_y - 16, 44, 16), Color(0.30, 0.26, 0.30))
			_draw_nameplate(px, ground_y - 26, "귀문(파괴)", Color(0.75, 0.75, 0.75))
		else:
			draw_rect(Rect2(px - 28, ground_y - 118, 12, 118), Color(0.32, 0.12, 0.34))
			draw_rect(Rect2(px + 16, ground_y - 118, 12, 118), Color(0.32, 0.12, 0.34))
			draw_rect(Rect2(px - 36, ground_y - 130, 72, 16), Color(0.22, 0.08, 0.24))
			draw_rect(Rect2(px - 16, ground_y - 110, 32, 110), Color(0.58, 0.18, 0.68, 0.8))
			_draw_nameplate(px, ground_y - 140, "귀문", Color(0.95, 0.65, 1.0))

	# 3. Campfire (본진)
	var flicker := sin(anim_time * 10.0) * 3.0
	draw_rect(Rect2(-24, ground_y - 10, 48, 10), Color(0.42, 0.26, 0.14))
	draw_colored_polygon(PackedVector2Array([
		Vector2(-14, ground_y - 10),
		Vector2(0, ground_y - 44 - flicker),
		Vector2(14, ground_y - 10),
	]), Color(0.96, 0.45, 0.12))
	draw_colored_polygon(PackedVector2Array([
		Vector2(-7, ground_y - 10),
		Vector2(0, ground_y - 28 - flicker * 0.5),
		Vector2(7, ground_y - 10),
	]), Color(1.0, 0.88, 0.28))
	_draw_nameplate(0, ground_y - 54, "본진", Color(1.0, 0.90, 0.65))

	# 3b. Hojo Treasury Vault Keeper (호조 금고지기)
	draw_rect(Rect2(vault_x - 14, ground_y - 36, 28, 36), Color(0.28, 0.34, 0.46))
	draw_rect(Rect2(vault_x - 18, ground_y - 44, 36, 10), Color(0.18, 0.22, 0.32))
	_draw_nameplate(vault_x, ground_y - 50, "호조 금고지기" if (vault_coins == 0 and vault_jades == 0) else "금고(엽%d·옥%d)" % [vault_coins, vault_jades], Color(0.84, 0.92, 1.0))

	# 4. Hidden Old Tree (고목)
	var tx := float(hidden_tree["x"])
	draw_rect(Rect2(tx - 16, ground_y - 96, 32, 96), Color(0.32, 0.22, 0.14))
	var canopy := Color(0.18, 0.58, 0.42) if hidden_tree.get("opened", false) else Color(0.24, 0.38, 0.22)
	draw_rect(Rect2(tx - 44, ground_y - 134, 88, 44), canopy)
	draw_rect(Rect2(tx - 28, ground_y - 156, 56, 26), canopy.lightened(0.12))
	if not hidden_tree.get("opened", false):
		draw_circle(Vector2(tx - 24, ground_y - 120 + sin(anim_time * 3.0) * 6.0), 4, Color(0.65, 1.0, 0.65))
		draw_circle(Vector2(tx + 26, ground_y - 106 + cos(anim_time * 2.7) * 6.0), 4, Color(0.65, 1.0, 0.65))
	_draw_nameplate(tx, ground_y - 164, "고목(완료)" if hidden_tree.get("opened", false) else "고목(3)", Color(0.72, 1.0, 0.78))
	if not hidden_tree.get("opened", false):
		_draw_cost_pips(tx, ground_y - 194, int(hidden_tree["coins"]), int(hidden_tree["cost"]))

	# 5. Shops (기와 가판대) + cost/progress pips
	for s in shops:
		var sx := float(s["x"])
		draw_rect(Rect2(sx - 24, ground_y - 44, 48, 44), Color(0.62, 0.48, 0.32))
		draw_rect(Rect2(sx - 28, ground_y - 52, 56, 10), Color(0.24, 0.26, 0.30))
		draw_rect(Rect2(sx - 20, ground_y - 60, 40, 10), Color(0.28, 0.30, 0.34))
		_draw_nameplate(sx, ground_y - 66, str(s["label"]), Color(1.0, 0.94, 0.76))
		_draw_cost_pips(sx, ground_y - 96, int(s["stock"]), int(s["cost"]))

	# 6. Farmlands (논) + cost/progress pips
	for fp in farm_plots:
		var fx := float(fp["x"])
		var built := bool(fp.get("built", false))
		draw_rect(Rect2(fx - 34, ground_y - 8, 68, 8), Color(0.28, 0.48, 0.62) if built else Color(0.46, 0.38, 0.26))
		if built:
			for gx in range(-26, 28, 12):
				draw_rect(Rect2(fx + gx, ground_y - 20, 4, 14), Color(0.48, 0.78, 0.28))
		_draw_nameplate(fx, ground_y - 26, "논(수확)" if built else "논(3)", Color(0.76, 0.96, 0.56))
		if not built:
			_draw_cost_pips(fx, ground_y - 56, int(fp["coins"]), int(balance.get_value("costs", "farm_plot", 3)))

	# 7. Walls (흙더미 -> 목책 -> 석벽) + cost/progress pips
	for w in walls:
		var wx := float(w["x"])
		var tier := int(w["tier"])
		if tier == 0:
			draw_colored_polygon(PackedVector2Array([
				Vector2(wx - 22, ground_y),
				Vector2(wx, ground_y - 20),
				Vector2(wx + 22, ground_y),
			]), Color(0.48, 0.38, 0.26))
			_draw_nameplate(wx, ground_y - 26, "흙더미(1)", Color(0.92, 0.85, 0.70))
			_draw_cost_pips(wx, ground_y - 56, int(w["coins"]), _get_wall_upgrade_cost(1))
		elif tier == 1:
			for px in [-12, -4, 4, 12]:
				draw_rect(Rect2(wx + px - 3, ground_y - 52, 6, 52), Color(0.58, 0.40, 0.20))
			_draw_nameplate(wx, ground_y - 58, "목책", Color(1.0, 0.90, 0.70))
			_draw_cost_pips(wx, ground_y - 88, int(w["coins"]), _get_wall_upgrade_cost(2))
		else:
			var h := 74.0 if tier == 2 else 98.0
			draw_rect(Rect2(wx - 18, ground_y - h, 36, h), Color(0.62, 0.64, 0.68))
			for cx in [-16, 0, 12]:
				draw_rect(Rect2(wx + cx, ground_y - h - 8, 8, 8), Color(0.72, 0.74, 0.78))
			_draw_nameplate(wx, ground_y - h - 14, "석벽 Lv.%d" % tier, Color(0.90, 0.94, 1.0))
			if tier < 3:
				_draw_cost_pips(wx, ground_y - h - 44, int(w["coins"]), _get_wall_upgrade_cost(tier + 1))

	# 8. Watchtowers (망루) + cost/progress pips
	for t in towers:
		var tx2 := float(t["x"])
		if int(t["tier"]) == 0:
			draw_rect(Rect2(tx2 - 16, ground_y - 16, 32, 16), Color(0.48, 0.42, 0.34))
			_draw_nameplate(tx2, ground_y - 22, "망루 터(3)", Color(0.86, 0.82, 0.74))
			_draw_cost_pips(tx2, ground_y - 52, int(t["coins"]), int(balance.get_value("costs", "tower_tier_1", 3)))
		else:
			draw_rect(Rect2(tx2 - 14, ground_y - 96, 8, 96), Color(0.52, 0.36, 0.20))
			draw_rect(Rect2(tx2 + 6, ground_y - 96, 8, 96), Color(0.52, 0.36, 0.20))
			draw_rect(Rect2(tx2 - 22, ground_y - 104, 44, 12), Color(0.44, 0.30, 0.18))
			draw_rect(Rect2(tx2 - 26, ground_y - 122, 52, 10), Color(0.22, 0.24, 0.30))
			_draw_nameplate(tx2, ground_y - 128, "망루", Color(0.94, 0.94, 0.98))

	# 9. Wildlife (토끼 / 사슴)
	for wl in wildlife:
		var wx := float(wl["x"])
		if str(wl["kind"]) == "deer":
			draw_rect(Rect2(wx - 12, ground_y - 22, 24, 14), Color(0.72, 0.50, 0.28))
			draw_rect(Rect2(wx - 10, ground_y - 10, 4, 10), Color(0.52, 0.34, 0.18))
			draw_rect(Rect2(wx + 6, ground_y - 10, 4, 10), Color(0.52, 0.34, 0.18))
			draw_rect(Rect2(wx + 8, ground_y - 30, 8, 10), Color(0.76, 0.54, 0.32))
			draw_rect(Rect2(wx + 12, ground_y - 38, 3, 8), Color(0.42, 0.28, 0.16))
			_draw_nameplate(wx, ground_y - 42, "사슴", Color(1.0, 0.88, 0.70))
		else:
			draw_rect(Rect2(wx - 7, ground_y - 10, 14, 10), Color(0.94, 0.94, 0.94))
			draw_rect(Rect2(wx - 4, ground_y - 18, 3, 8), Color(0.96, 0.88, 0.90))
			draw_rect(Rect2(wx + 1, ground_y - 18, 3, 8), Color(0.96, 0.88, 0.90))

	# 10. Peddler (보부상 + 황금 봇짐)
	var ped_x := float(peddler["x"])
	draw_rect(Rect2(ped_x - 10, ground_y - 36, 20, 28), Color(0.68, 0.32, 0.72)) # purple coat
	draw_rect(Rect2(ped_x - 6, ground_y - 46, 12, 10), Color(0.96, 0.82, 0.68)) # head
	draw_rect(Rect2(ped_x - 12, ground_y - 52, 24, 6), Color(0.18, 0.18, 0.22)) # gat hat
	draw_rect(Rect2(ped_x + 8, ground_y - 34, 16, 18), Color(0.96, 0.78, 0.24)) # golden bundle
	_draw_nameplate(ped_x, ground_y - 56, "보부상(3)", Color(1.0, 0.82, 1.0))

	# 11. Units with distinct pixel silhouettes + nameplates
	for u in units:
		var ux := float(u["x"])
		var job := int(u["job"])
		match job:
			Job.VAGRANT:
				draw_rect(Rect2(ux - 7, ground_y - 26, 14, 26), Color(0.54, 0.54, 0.56))
				draw_rect(Rect2(ux - 5, ground_y - 34, 10, 8), Color(0.92, 0.78, 0.64))
				_draw_nameplate(ux, ground_y - 40, "방랑자(1)", Color(0.86, 0.86, 0.88))
			Job.PEASANT:
				draw_rect(Rect2(ux - 7, ground_y - 28, 14, 28), Color(0.88, 0.84, 0.74))
				draw_rect(Rect2(ux - 5, ground_y - 36, 10, 8), Color(0.94, 0.80, 0.66))
				_draw_nameplate(ux, ground_y - 42, "백성", Color(0.98, 0.96, 0.88))
			Job.ARCHER:
				draw_rect(Rect2(ux - 8, ground_y - 30, 16, 30), Color(0.22, 0.68, 0.34))
				draw_rect(Rect2(ux - 5, ground_y - 38, 10, 8), Color(0.94, 0.80, 0.66))
				draw_rect(Rect2(ux - 10, ground_y - 42, 20, 4), Color(0.20, 0.22, 0.20)) # hat
				draw_rect(Rect2(ux + 8, ground_y - 32, 3, 20), Color(0.58, 0.38, 0.18)) # bow
				_draw_nameplate(ux, ground_y - 48, "활잡이", Color(0.68, 1.0, 0.74))
			Job.BUILDER:
				draw_rect(Rect2(ux - 8, ground_y - 30, 16, 30), Color(0.24, 0.48, 0.84))
				draw_rect(Rect2(ux - 5, ground_y - 38, 10, 8), Color(0.94, 0.80, 0.66))
				draw_rect(Rect2(ux + 8, ground_y - 34, 8, 6), Color(0.72, 0.74, 0.78)) # hammer
				_draw_nameplate(ux, ground_y - 44, "목수", Color(0.70, 0.86, 1.0))
			Job.FARMER:
				draw_rect(Rect2(ux - 8, ground_y - 30, 16, 30), Color(0.86, 0.70, 0.20))
				draw_rect(Rect2(ux - 12, ground_y - 42, 24, 6), Color(0.88, 0.78, 0.38)) # satgat
				_draw_nameplate(ux, ground_y - 48, "농민", Color(1.0, 0.92, 0.56))
			Job.OFFICER:
				draw_rect(Rect2(ux - 10, ground_y - 36, 20, 36), Color(0.76, 0.18, 0.20))
				draw_rect(Rect2(ux - 7, ground_y - 48, 14, 10), Color(0.20, 0.20, 0.24)) # helmet
				draw_rect(Rect2(ux + 10, ground_y - 52, 3, 44), Color(0.88, 0.86, 0.76)) # spear
				_draw_nameplate(ux, ground_y - 54, "무관", Color(1.0, 0.72, 0.72))

	# 12. Dokkaebi (도깨비: red monster + horns + spiked club)
	for e in dokkaebis:
		var ex := float(e["x"])
		draw_rect(Rect2(ex - 12, ground_y - 40, 24, 40), Color(0.84, 0.18, 0.22))
		draw_rect(Rect2(ex - 10, ground_y - 50, 5, 10), Color(0.96, 0.92, 0.80)) # horn L
		draw_rect(Rect2(ex + 5, ground_y - 50, 5, 10), Color(0.96, 0.92, 0.80)) # horn R
		draw_rect(Rect2(ex - 6, ground_y - 32, 4, 4), Color(1.0, 0.95, 0.35)) # eye L
		draw_rect(Rect2(ex + 2, ground_y - 32, 4, 4), Color(1.0, 0.95, 0.35)) # eye R
		draw_rect(Rect2(ex + 12, ground_y - 34, 8, 22), Color(0.32, 0.24, 0.20)) # club
		_draw_nameplate(ex, ground_y - 54, "도깨비", Color(1.0, 0.58, 0.58))

	# 13. Dropped Yeopjeon (엽전: square center hole)
	for c in dropped_coins:
		_draw_yeopjeon(Vector2(float(c["x"]), ground_y - 8), 8.0)

	for fx in drop_fx_list:
		var age := float(fx["age"])
		var fy := ground_y - 60.0 + age * 82.0
		_draw_yeopjeon(Vector2(float(fx["x"]), minf(ground_y - 10.0, fy)), 9.0)

	if royal_seal_dropped:
		draw_rect(Rect2(royal_seal_x - 10, ground_y - 20, 20, 20), Color(0.98, 0.88, 0.20))
		_draw_nameplate(royal_seal_x, ground_y - 26, "어보!", Color(1.0, 0.96, 0.45))

	# 14. General AI (궁장: teal armor + feathered helmet)
	var gx := float(general["x"])
	draw_rect(Rect2(gx - 11, ground_y - 44, 22, 44), Color(0.16, 0.54, 0.62))
	draw_rect(Rect2(gx - 7, ground_y - 54, 14, 10), Color(0.96, 0.82, 0.68))
	draw_rect(Rect2(gx - 10, ground_y - 62, 20, 8), Color(0.14, 0.28, 0.36))
	draw_rect(Rect2(gx - 2, ground_y - 72, 4, 10), Color(0.95, 0.32, 0.26)) # plume
	_draw_nameplate(gx, ground_y - 78, "궁장", Color(0.60, 0.96, 1.0))

	# 15. King (왕 + 곤룡포 + 어보 + 말/해태 + 보호 부적 오라)
	if has_protection_talisman:
		draw_circle(Vector2(king_x, ground_y - 38), 42, Color(0.45, 0.95, 0.80, 0.28))
	# Mount silhouette
	if current_mount == "haetae":
		draw_rect(Rect2(king_x - 24, ground_y - 24, 48, 18), Color(0.24, 0.78, 0.72))
		draw_rect(Rect2(king_x - 20, ground_y - 8, 6, 8), Color(0.18, 0.56, 0.54))
		draw_rect(Rect2(king_x + 14, ground_y - 8, 6, 8), Color(0.18, 0.56, 0.54))
		draw_rect(Rect2(king_x + king_facing * 18 - 4, ground_y - 36, 8, 14), Color(0.96, 0.82, 0.28)) # horn
	else:
		draw_rect(Rect2(king_x - 22, ground_y - 22, 44, 14), Color(0.56, 0.34, 0.18)) # horse body
		draw_rect(Rect2(king_x - 18, ground_y - 8, 5, 8), Color(0.42, 0.24, 0.12))
		draw_rect(Rect2(king_x + 13, ground_y - 8, 5, 8), Color(0.42, 0.24, 0.12))
		draw_rect(Rect2(king_x + king_facing * 16 - 5, ground_y - 34, 10, 14), Color(0.62, 0.38, 0.20)) # neck/head

	# King body (곤룡포 red + gold trim)
	draw_rect(Rect2(king_x - 12, ground_y - 54, 24, 34), Color(0.84, 0.16, 0.18))
	draw_rect(Rect2(king_x - 6, ground_y - 46, 12, 12), Color(0.98, 0.82, 0.24)) # dragon emblem
	draw_rect(Rect2(king_x - 7, ground_y - 64, 14, 10), Color(0.96, 0.82, 0.68)) # face
	draw_rect(Rect2(king_x - 9, ground_y - 72, 18, 8), Color(0.14, 0.14, 0.18)) # ikseongwan
	if has_royal_seal:
		draw_rect(Rect2(king_x - 6, ground_y - 82, 12, 10), Color(1.0, 0.92, 0.32)) # royal seal
	_draw_nameplate(king_x, ground_y - 88, "주머니 가득" if is_pouch_full() else "왕", Color(1.0, 0.46, 0.42) if is_pouch_full() else Color(1.0, 0.94, 0.45))
	# Visual yeopjeon stack beside/above King proportional to carried amount
	var stack_n := mini(6, int(ceil(float(king_coins) / 3.0)))
	for si in range(stack_n):
		_draw_yeopjeon(Vector2(king_x - 24, ground_y - 54 - float(si) * 6.0), 4.5)

	# 16. Tap-to-move ripple & directional arrow indicator
	if ripple_timer > 0.0:
		var prog := 1.0 - (ripple_timer / 0.55)
		var r := 16.0 + prog * 34.0
		var alpha := clampf(1.0 - prog, 0.0, 1.0)
		draw_arc(ripple_world_pos, r, 0.0, TAU, 24, Color(1.0, 0.94, 0.58, alpha), 3.0)
		var arrow_txt := "◀" if ripple_dir < 0.0 else "▶"
		draw_string(KOREAN_FONT, ripple_world_pos + Vector2(-10, 8), arrow_txt, HORIZONTAL_ALIGNMENT_CENTER, 20, 26, Color(1.0, 0.96, 0.65, alpha))
