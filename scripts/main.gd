extends Node2D

## 킹덤오브조선 (Kingdom of Joseon) - Sprint 9 Build (Town growth, Seasons, Fire Cart, Crown Prince art)
## Includes:
## - All Sprint 1-8 core mechanics (hunting, farming, General AI, Hidden Tree, Peddler, Officer Squad, Mounts, Pouch/Vault)
## - Sprint 9: Town center tier 1->2->3 (unlocks wall Lv.3 / tower Lv.2 / fire cart / hwacha), seasons (4 days each,
##   winter harvest penalty + snow), fire cart & hwacha night bombardment, watchtower auto-arrows, 3-day+ economy tuning
## - Protagonist is the Crown Prince (세자): indigo/azure riding attire with ikseongwan, animated riding pose
## - Parallax mountain backdrop, fog, pine/bamboo silhouettes, fire/torch glow, seasonal particles & snow
## - Embedded OFL Korean font (NanumGothic), code-drawn pixel art, nameplates, screen-wide tap-to-move, yeopjeon drop button

const BalanceScript := preload("res://scripts/balance.gd")
const KOREAN_FONT: Font = preload("res://assets/fonts/NanumGothic-Regular.ttf")
const AUTOSAVE_PATH := "user://save.json"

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
var is_victory := false
var game_over_reason := ""
var game_started := false
var total_dokkaebi_defeated := 0
var brute_warned_tonight := false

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

# Sprint 9: town center, seasons, fire carts, economy, battle fx
var town_center: Dictionary = {}
var fire_carts: Array[Dictionary] = []
var battle_fx: Array[Dictionary] = []
var particles: Array[Dictionary] = []
var banner_override_text := ""
var banner_override_timer := 0.0
var last_upkeep_paid := 0
var last_upkeep_day := 0
var rest_day_today := false
var king_moving := false
var ride_cycle := 0.0
var fire_master: Dictionary = {}
var hidden_shrine: Dictionary = {}
var dice_board: Dictionary = {}
var region_idx := 0
var shrine_blessing := false
var morale_timer := 0.0
var tutorial_step := 0
var sfx_muted := false
var volume_step := 2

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
var season_label: Label
var title_overlay: Control
var result_overlay: Control
var result_title_label: Label
var result_stats_label: Label
var btn_new_game: Button
var btn_continue: Button
var btn_restart: Button
var btn_next_region: Button
var hint_label: Label
var btn_mute: Button
var btn_volume: Button
var btn_action: Button
var btn_promote: Button
var btn_squad: Button
var btn_special: Button
var last_dice_result := ""
var hit_flash_rect: ColorRect
var hit_flash_timer := 0.0
var shake_timer := 0.0
var sfx_streams: Dictionary = {}
var bgm_day_stream: AudioStreamWAV
var bgm_night_stream: AudioStreamWAV
var bgm_player: AudioStreamPlayer
var sfx_players: Array[AudioStreamPlayer] = []
var sfx_next_player := 0
var audio_unlocked := false
var audio_built := false
var sfx_play_count := 0
var bgm_current := ""
var cheongryong_unlocked := false
const AUDIO_RATE := 16000


func _ready() -> void:
	balance = BalanceScript.load_from_file()
	_apply_balance()
	_init_world()
	if is_headless_test:
		game_started = true
	else:
		game_started = false
		_setup_camera_and_hud()
		_setup_overlays()
		_show_title_overlay()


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


func _init_world(region_index: int = -1) -> void:
	if region_index >= 0:
		var regs: Array = balance.data.get("regions", [])
		region_idx = clampi(region_index, 0, maxi(0, regs.size() - 1))
	day = 1
	phase = Phase.DAY
	phase_timer = day_duration
	dusk_triggered_today = false
	last_dawn_summary = ""
	is_game_over = false
	is_victory = false
	game_over_reason = ""
	total_dokkaebi_defeated = 0
	brute_warned_tonight = false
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
	battle_fx.clear()
	particles.clear()
	banner_override_text = ""
	banner_override_timer = 0.0
	last_upkeep_paid = 0
	last_upkeep_day = 0
	rest_day_today = false
	king_moving = false
	ride_cycle = 0.0
	shrine_blessing = false
	morale_timer = 0.0
	tutorial_step = 0
	has_moved_once = false
	has_dropped_once = false
	drop_btn_held = false
	drop_hold_timer = 0.0
	hit_flash_timer = 0.0
	shake_timer = 0.0

	# Fixed-slot walls (흙더미 -> 나무 성벽 -> 석벽)
	walls = [
		{"id": "wall_L", "x": -340.0, "tier": 0, "hp": 0.0, "max_hp": 0.0, "coins": 0, "side": -1},
		{"id": "wall_R", "x": 340.0, "tier": 0, "hp": 0.0, "max_hp": 0.0, "coins": 0, "side": 1},
	]
	# Watchtowers (망루: 3)
	towers = [
		{"id": "tower_L", "x": -270.0, "tier": 0, "coins": 0, "side": -1, "attack_timer": 0.0},
		{"id": "tower_R", "x": 270.0, "tier": 0, "coins": 0, "side": 1, "attack_timer": 0.0},
	]
	# Town center (본진: 모닥불 -> 궁궐 문 -> 궁궐)
	town_center = {
		"x": float(balance.get_value("town_center", "x", 0.0)),
		"tier": 1,
		"max_tier": int(balance.get_value("town_center", "max_tier", 3)),
		"coins": 0,
	}
	# Fire cart sites (화차 -> 신기전)
	fire_carts.clear()
	var fc_sites: Array = balance.get_value("fire_cart", "sites", [-480.0, 580.0])
	for si in range(fc_sites.size()):
		fire_carts.append({
			"id": "fire_cart_%d" % si,
			"x": float(fc_sites[si]),
			"tier": 0,
			"coins": 0,
			"attack_timer": 0.0,
			"side": -1 if float(fc_sites[si]) < 0.0 else 1,
		})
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
		{"x": 780.0},
	]
	# Portals (귀문) with HP & counterattack wave on destruction
	var reg: Dictionary = _get_region()
	var p_hp := float(reg.get("portal_hp", balance.get_value("portals", "hp", 60.0)))
	portals = [
		{"id": "portal_L", "x": left_portal_x, "side": -1, "hp": p_hp, "max_hp": p_hp, "destroyed": false},
		{"id": "portal_R", "x": right_portal_x, "side": 1, "hp": p_hp, "max_hp": p_hp, "destroyed": false},
	]
	counter_wave_triggered_count = 0
	squad_order_active = false
	squad_target_portal_idx = 1

	# Mounts (기본 말 / 해태 / 청룡)
	mount_stable_x = float(balance.get_value("mounts", "stable_x", -150.0))
	current_mount = "horse"
	haetae_unlocked = false
	cheongryong_unlocked = false
	_apply_mount_stats("horse")

	# Sprint 12: hidden shrine (오래된 성황당) & dice board (저잣거리 주사위)
	hidden_shrine = {
		"x": float(balance.get_value("hidden_shrine", "x", 920.0)),
		"cost": int(balance.get_value("hidden_shrine", "cost", 5)),
		"coins": 0,
		"opened": false,
	}
	dice_board = {
		"x": float(balance.get_value("dice_board", "x", 680.0)),
		"cost": int(balance.get_value("dice_board", "cost", 2)),
		"daily_limit": int(balance.get_value("dice_board", "daily_limit", 5)),
		"cooldown_sec": float(balance.get_value("dice_board", "cooldown_sec", 8.0)),
		"rolls_today": 0,
		"cooldown_left": 0.0,
		"total_rolled": 0,
		"last_outcome": "",
	}
	last_dice_result = ""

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
	# Fire Master (화포장) - recruited later (Sprint 12)
	fire_master = {
		"unlocked": false,
		"name": str(balance.get_value("fire_master", "name", "화포장")),
		"x": float(balance.get_value("fire_master", "post_x", -230.0)),
		"coins": 0,
		"attack_timer": 0.0,
		"bubble": "",
	}

	# Starter units
	_spawn_unit(Job.VAGRANT, -690.0)
	_spawn_unit(Job.VAGRANT, 780.0)
	_spawn_unit(Job.VAGRANT, -520.0)
	_spawn_unit(Job.ARCHER, -60.0)
	_spawn_unit(Job.BUILDER, 60.0)

	# Starter wildlife entities (토끼 1, 사슴 3)
	_spawn_wildlife("rabbit", -430.0)
	_spawn_wildlife("rabbit", 420.0)
	_spawn_wildlife("deer", 560.0)
	_hide_overlays()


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
	top_bg.size = Vector2(830, 68)
	top_bg.color = Color(0.06, 0.07, 0.10, 0.62)
	top_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(top_bg)

	hud_label = Label.new()
	hud_label.position = Vector2(22, 16)
	hud_label.add_theme_font_override("font", KOREAN_FONT)
	hud_label.add_theme_font_size_override("font_size", 19)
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

	# --- Sprint 11: mute / volume buttons (top-right, under yeopjeon panel) ---
	btn_mute = Button.new()
	btn_mute.anchor_left = 1.0
	btn_mute.anchor_right = 1.0
	btn_mute.offset_left = -210.0
	btn_mute.offset_right = -16.0
	btn_mute.offset_top = 92.0
	btn_mute.offset_bottom = 128.0
	_style_hud_small_button(btn_mute)
	btn_mute.pressed.connect(func() -> void:
		unlock_audio()
		toggle_mute()
	)
	hud_layer.add_child(btn_mute)

	btn_volume = Button.new()
	btn_volume.anchor_left = 1.0
	btn_volume.anchor_right = 1.0
	btn_volume.offset_left = -210.0
	btn_volume.offset_right = -16.0
	btn_volume.offset_top = 132.0
	btn_volume.offset_bottom = 168.0
	_style_hud_small_button(btn_volume)
	btn_volume.pressed.connect(func() -> void:
		unlock_audio()
		cycle_volume()
	)
	hud_layer.add_child(btn_volume)

	# --- Sprint 12: bottom-left action buttons (context / promote / squad / mount special) ---
	btn_action = _make_hud_action_button("", -208.0, -164.0)
	btn_action.pressed.connect(func() -> void:
		unlock_audio()
		_do_context_action()
	)
	btn_promote = _make_hud_action_button("무관 승진 (%d엽전)" % int(balance.get_value("costs", "promote_officer", 4)), -160.0, -116.0)
	btn_promote.pressed.connect(func() -> void:
		unlock_audio()
		_do_promote_officer()
	)
	btn_squad = _make_hud_action_button("무관 귀문 공략", -112.0, -68.0)
	btn_squad.pressed.connect(func() -> void:
		unlock_audio()
		_do_squad_attack()
	)
	btn_special = _make_hud_action_button("탈것 특수능력", -64.0, -20.0)
	btn_special.pressed.connect(func() -> void:
		unlock_audio()
		_do_mount_special()
	)

	# --- Hit flash overlay (red vignette flash on damage) ---
	hit_flash_rect = ColorRect.new()
	hit_flash_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	hit_flash_rect.color = Color(0.95, 0.18, 0.14, 0.0)
	hit_flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(hit_flash_rect)

	# --- Audio players (BGM + SFX pool) ---
	bgm_player = AudioStreamPlayer.new()
	add_child(bgm_player)
	for _i in range(4):
		var sp := AudioStreamPlayer.new()
		add_child(sp)
		sfx_players.append(sp)
	_update_audio_button_labels()


func _style_hud_small_button(btn: Button) -> void:
	btn.add_theme_font_override("font", KOREAN_FONT)
	btn.add_theme_font_size_override("font_size", 16)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.09, 0.12, 0.78)
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_top = 2
	sb.border_width_bottom = 2
	sb.border_color = Color(0.72, 0.62, 0.36)
	sb.corner_radius_top_left = 9
	sb.corner_radius_top_right = 9
	sb.corner_radius_bottom_left = 9
	sb.corner_radius_bottom_right = 9
	btn.add_theme_stylebox_override("normal", sb)
	var sb_hover := sb.duplicate()
	sb_hover.bg_color = Color(0.16, 0.17, 0.22, 0.9)
	btn.add_theme_stylebox_override("hover", sb_hover)
	btn.add_theme_stylebox_override("pressed", sb_hover)
	btn.add_theme_color_override("font_color", Color(0.96, 0.90, 0.74))


func _make_hud_action_button(label: String, top_off: float, bottom_off: float) -> Button:
	var b := Button.new()
	b.text = label
	b.anchor_left = 0.0
	b.anchor_right = 0.0
	b.anchor_top = 1.0
	b.anchor_bottom = 1.0
	b.offset_left = 16.0
	b.offset_right = 300.0
	b.offset_top = top_off
	b.offset_bottom = bottom_off
	_style_hud_small_button(b)
	var sb_dis := StyleBoxFlat.new()
	sb_dis.bg_color = Color(0.06, 0.07, 0.09, 0.5)
	sb_dis.border_width_left = 2
	sb_dis.border_width_right = 2
	sb_dis.border_width_top = 2
	sb_dis.border_width_bottom = 2
	sb_dis.border_color = Color(0.32, 0.30, 0.26)
	sb_dis.corner_radius_top_left = 9
	sb_dis.corner_radius_top_right = 9
	sb_dis.corner_radius_bottom_left = 9
	sb_dis.corner_radius_bottom_right = 9
	b.add_theme_stylebox_override("disabled", sb_dis)
	b.add_theme_color_override("font_disabled_color", Color(0.48, 0.48, 0.50))
	hud_layer.add_child(b)
	return b


func _get_context_action() -> Dictionary:
	if is_game_over or is_victory:
		return {"id": "", "label": "", "enabled": false}
	if not peddler.is_empty() and absf(king_x - float(peddler.get("x", 520.0))) <= 90.0:
		return {"id": "peddler", "label": "보부상 봇짐 (%d엽전)" % int(peddler.get("cost", 3)), "enabled": can_buy_peddler_bundle()}
	if not dice_board.is_empty() and absf(king_x - float(dice_board.get("x", 680.0))) <= 90.0:
		return {"id": "dice", "label": "주사위 굴리기 (%d엽전)" % int(dice_board.get("cost", 2)), "enabled": can_roll_dice()}
	if absf(king_x - mount_stable_x) <= 90.0:
		var nm := _next_mount_id()
		var nm_label := str(balance.data.get("mounts", {}).get(nm, {}).get("label", nm))
		return {"id": "mount", "label": "탈것 바꾸기 → %s" % nm_label, "enabled": true}
	if can_recruit_fire_master():
		return {"id": "fire_master", "label": "화포장 영입 (%d엽전)" % int(balance.get_value("fire_master", "cost", 8)), "enabled": true}
	return {"id": "", "label": "", "enabled": false}


func _next_mount_id() -> String:
	var order := ["horse", "haetae", "cheongryong"]
	var idx := order.find(current_mount)
	return str(order[(idx + 1) % order.size()])


func _do_context_action() -> void:
	var act := _get_context_action()
	if not bool(act.get("enabled", false)):
		return
	match str(act.get("id", "")):
		"peddler":
			open_peddler_bundle()
		"dice":
			roll_dice()
		"mount":
			switch_mount(_next_mount_id())
		"fire_master":
			recruit_fire_master()


func _do_promote_officer() -> void:
	promote_officer()


func _do_squad_attack() -> void:
	var best := -1
	var best_d := INF
	for i in range(portals.size()):
		if not portals[i].get("destroyed", false):
			var dd := absf(float(portals[i]["x"]) - king_x)
			if dd < best_d:
				best_d = dd
				best = i
	if best != -1:
		if command_squad_attack_portal(best):
			add_banner("무관 출동! %s 귀문 공략" % ("왼쪽" if best == 0 else "오른쪽"), 2.0)


func _do_mount_special() -> void:
	var res := use_mount_special()
	if bool(res.get("ok", false)):
		play_sfx("cannon")


func _process(delta: float) -> void:
	if is_headless_test:
		return
	anim_time += delta
	if not game_started:
		queue_redraw()
		return
	if hit_flash_timer > 0.0:
		hit_flash_timer = maxf(0.0, hit_flash_timer - delta)
	if shake_timer > 0.0:
		shake_timer = maxf(0.0, shake_timer - delta)
	step_simulation(delta)
	_update_bgm_for_phase()
	if cam != null:
		var shake_amp := 0.0
		if shake_timer > 0.0:
			shake_amp = 8.0 * (shake_timer / 0.32)
		cam.position = Vector2(
			lerpf(cam.position.x, king_x, minf(1.0, delta * 6.0)) + sin(anim_time * 73.0) * shake_amp,
			360.0 + cos(anim_time * 61.0) * shake_amp
		)
	if hit_flash_rect != null:
		hit_flash_rect.color = Color(0.95, 0.18, 0.14, clampf(hit_flash_timer * 1.0, 0.0, 0.32))
	_update_hud()
	queue_redraw()


func _is_point_on_drop_button(screen_pos: Vector2) -> bool:
	if btn_drop != null and btn_drop.visible and btn_drop.get_global_rect().has_point(screen_pos):
		return true
	for b in [btn_mute, btn_volume, btn_action, btn_promote, btn_squad, btn_special]:
		if b != null and b.visible and b.get_global_rect().has_point(screen_pos):
			return true
	return false


func handle_world_pointer_press(screen_pos: Vector2, king_screen_x: float) -> bool:
	# Drop button takes priority and never triggers movement
	if _is_point_on_drop_button(screen_pos):
		return false
	unlock_audio()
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
	if is_game_over or is_victory or not game_started:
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
	if is_game_over or is_victory or not game_started:
		return

	if king_invuln > 0.0:
		king_invuln = maxf(0.0, king_invuln - delta)
	if banner_override_timer > 0.0:
		banner_override_timer = maxf(0.0, banner_override_timer - delta)
		if banner_override_timer <= 0.0:
			banner_override_text = ""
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
	king_moving = absf(axis) > 0.01
	if king_moving:
		king_facing = signf(axis)
		king_x = clampf(king_x + axis * king_speed * delta, world_min_x + 40.0, world_max_x - 40.0)
		ride_cycle += delta * king_speed * 0.055
	else:
		ride_cycle += delta * 2.0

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

	# 6b. Watchtowers auto-arrows & fire cart bombardment
	_update_towers(delta)
	_update_fire_carts(delta)

	# 6c. Battle fx & particles
	_update_fx(delta)
	_update_tutorial()

	# 7. General AI (궁장) & Fire Master AI (화포장)
	_update_general(delta)
	_update_fire_master(delta)

	# 8. Dokkaebi AI
	_update_dokkaebis(delta)

	# 8b. Peddler & dice cooldowns
	if float(peddler.get("cooldown_left", 0.0)) > 0.0:
		peddler["cooldown_left"] = maxf(0.0, float(peddler["cooldown_left"]) - delta)
	if float(dice_board.get("cooldown_left", 0.0)) > 0.0:
		dice_board["cooldown_left"] = maxf(0.0, float(dice_board["cooldown_left"]) - delta)
	if morale_timer > 0.0:
		morale_timer = maxf(0.0, morale_timer - delta)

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


# =========================================================
# Sprint 9: Seasons, Town Center, Fire Cart, Economy helpers
# =========================================================
func get_season_days() -> int:
	return maxi(1, int(balance.get_value("season", "days_per_season", 4)))


func get_season_index(for_day: int = -1) -> int:
	var d := day if for_day < 0 else for_day
	var names: Array = balance.get_value("season", "order", ["봄", "여름", "가을", "겨울"])
	return int((maxi(1, d) - 1) / get_season_days()) % maxi(1, names.size())


func get_season_name(for_day: int = -1) -> String:
	var names: Array = balance.get_value("season", "order", ["봄", "여름", "가을", "겨울"])
	return str(names[get_season_index(for_day)])


func is_winter(for_day: int = -1) -> bool:
	return get_season_name(for_day) == "겨울"


func get_town_tier() -> int:
	return int(town_center.get("tier", 1))


func _town_label(t: int) -> String:
	var labels: Array = balance.get_value("town_center", "labels", ["모닥불", "궁궐 문", "궁궐"])
	return str(labels[clampi(t - 1, 0, labels.size() - 1)])


func get_town_upgrade_cost(next_tier: int) -> int:
	match next_tier:
		2: return int(balance.get_value("costs", "town_tier_2", 8))
		3: return int(balance.get_value("costs", "town_tier_3", 16))
	return 999


func can_upgrade_town() -> bool:
	return get_town_tier() < int(town_center.get("max_tier", 3))


func upgrade_town_center() -> bool:
	if not can_upgrade_town():
		return false
	var next_t := get_town_tier() + 1
	var cost := get_town_upgrade_cost(next_t)
	if king_coins < cost:
		return false
	king_coins -= cost
	town_center["tier"] = next_t
	town_center["coins"] = 0
	add_banner("본진 성장: %s! %s" % [_town_label(next_t), _town_unlock_text(next_t)], 3.0)
	_spawn_particles("build", float(town_center["x"]), 14)
	play_sfx("build")
	_autosave("upgrade_town_t%d" % next_t)
	return true


func _town_unlock_text(t: int) -> String:
	if t == 2:
		return "석벽 Lv.3 · 망루 강화 · 화차 해금"
	if t == 3:
		return "신기전 해금"
	return ""


func can_upgrade_wall_to(target_tier: int) -> bool:
	if target_tier == 3:
		return get_town_tier() >= int(balance.get_value("town_center", "unlock_town_tier_for_wall_tier_3", 2))
	return target_tier >= 1 and target_tier <= 3


func can_upgrade_tower_to(target_tier: int) -> bool:
	if target_tier == 2:
		return get_town_tier() >= int(balance.get_value("town_center", "unlock_town_tier_for_tower_tier_2", 2))
	return target_tier == 1


func is_fire_cart_unlocked(target_tier: int) -> bool:
	var req: Array = balance.get_value("fire_cart", "required_town_tier", [0, 2, 3])
	var idx := clampi(target_tier, 0, req.size() - 1)
	return get_town_tier() >= int(req[idx])


func get_fire_cart_cost(target_tier: int) -> int:
	var costs: Array = balance.get_value("fire_cart", "tier_costs", [0, 6, 8])
	return int(costs[clampi(target_tier, 0, costs.size() - 1)])


func get_fire_cart_tier_cfg(tier: int) -> Dictionary:
	var tiers: Array = balance.get_value("fire_cart", "tiers", [])
	if tier < 0 or tier >= tiers.size():
		return {}
	return tiers[tier]


func get_wildlife_respawn_interval() -> float:
	var base := float(balance.get_value("economy", "wildlife_respawn_base_sec", 18.0))
	var extra := float(balance.get_value("economy", "wildlife_respawn_extra_sec_per_day_after_3", 4.0))
	var cap := float(balance.get_value("economy", "wildlife_respawn_cap_sec", 30.0))
	var interval := minf(cap, base + maxf(0.0, float(day - 3)) * extra)
	if is_winter():
		interval *= float(balance.data.get("season", {}).get("winter", {}).get("wildlife_respawn_mult", 1.5))
	return interval


func get_farm_interval() -> float:
	var base := float(balance.get_value("units", "farmer_interval_sec", 20.0))
	var extra := float(balance.get_value("economy", "farm_interval_extra_sec_per_day_after_3", 4.0))
	var cap := float(balance.get_value("economy", "farm_interval_cap_sec", 36.0))
	var interval := minf(cap, base + maxf(0.0, float(day - 3)) * extra)
	if is_winter():
		interval *= float(balance.data.get("season", {}).get("winter", {}).get("farm_interval_mult", 2.0))
	return interval


func get_hunt_reward(base_reward: int) -> int:
	var mult := 1.0
	if is_winter():
		mult = float(balance.data.get("season", {}).get("winter", {}).get("hunt_income_mult", 0.5))
	return int(floor(float(base_reward) * mult + 0.0001))


func _job_key(job: int) -> String:
	match job:
		Job.VAGRANT: return "vagrant"
		Job.PEASANT: return "peasant"
		Job.ARCHER: return "archer"
		Job.BUILDER: return "builder"
		Job.FARMER: return "farmer"
		Job.OFFICER: return "officer"
	return "peasant"


func get_daily_upkeep() -> int:
	var start_day := int(balance.get_value("economy", "upkeep_start_day", 3))
	if day < start_day:
		return 0
	var weights: Dictionary = balance.get_value("economy", "upkeep_weights", {})
	var total := 0.0
	for u in units:
		total += float(weights.get(_job_key(int(u["job"])), 1))
	total += float(weights.get("general", 2))
	if bool(fire_master.get("unlocked", false)):
		total += float(weights.get("fire_master", 1))
	var growth := float(balance.get_value("economy", "upkeep_growth_per_day_after_3", 0.15))
	var cap_mult := float(balance.get_value("economy", "upkeep_max_mult", 2.0))
	total *= minf(cap_mult, 1.0 + maxf(0.0, float(day - 3)) * growth)
	return int(ceil(total))


func _apply_daily_upkeep() -> int:
	var due := get_daily_upkeep()
	last_upkeep_day = day
	if due <= 0:
		last_upkeep_paid = 0
		return 0
	# 차감 후 최소 보유 엽전은 남긴다 (0으로 오래 붙지 않도록)
	var reserve := int(balance.get_value("economy", "upkeep_reserve_coins", 3))
	var total_avail := king_coins + vault_coins
	var payable := maxi(0, mini(due, total_avail - mini(reserve, total_avail)))
	var from_pouch := mini(king_coins, payable)
	king_coins -= from_pouch
	var remain := payable - from_pouch
	var from_vault := mini(vault_coins, remain)
	vault_coins -= from_vault
	last_upkeep_paid = from_pouch + from_vault
	if last_upkeep_paid > 0:
		add_banner("군량·녹봉 %d엽전 지출" % last_upkeep_paid, 2.5)
	return last_upkeep_paid


func add_banner(text: String, duration: float = 3.0) -> void:
	banner_override_text = text
	banner_override_timer = duration


func get_tutorial_hint() -> String:
	var steps: Array = balance.get_value("tutorial", "steps", [])
	if tutorial_step >= steps.size() or steps.is_empty():
		return ""
	return "[힌트 %d/%d] %s" % [tutorial_step + 1, steps.size(), str(steps[tutorial_step].get("text", ""))]


func _any_wall_built() -> bool:
	for w in walls:
		if int(w["tier"]) >= 1:
			return true
	return false


func _update_tutorial() -> void:
	var steps: Array = balance.get_value("tutorial", "steps", [])
	if tutorial_step >= steps.size() or steps.is_empty():
		return
	var sid := str(steps[tutorial_step].get("id", ""))
	var advanced := false
	match sid:
		"move":
			advanced = has_moved_once
		"drop":
			advanced = has_dropped_once
		"defense":
			advanced = _any_wall_built() and count_units(Job.ARCHER) >= 2
		"portal":
			advanced = count_units(Job.OFFICER) >= 1 and squad_order_active and not is_victory
	if advanced:
		tutorial_step += 1
		if tutorial_step < steps.size():
			add_banner("다음 힌트: " + str(steps[tutorial_step].get("text", "")), 2.5)
		else:
			add_banner("힌트 완료! 이제 한양을 지켜낼 차례입니다.", 2.5)


func _get_region(idx: int = -1) -> Dictionary:
	var regs: Array = balance.data.get("regions", [])
	if regs.is_empty():
		return {}
	var i := clampi(region_idx if idx < 0 else idx, 0, regs.size() - 1)
	return regs[i]


func is_blood_moon_night(for_day: int = -1) -> bool:
	var d := day if for_day < 0 else for_day
	var every := int(balance.get_value("blood_moon", "every_days", 5))
	var first := int(balance.get_value("blood_moon", "first_day", 5))
	return every > 0 and d >= first and (d - first) % every == 0


func is_rest_day(for_day: int = -1) -> bool:
	var d := day if for_day < 0 else for_day
	return d > 1 and is_blood_moon_night(d - 1)


func get_night_wave_count(for_day: int = -1) -> int:
	var d := day if for_day < 0 else for_day
	var base := get_wave_count_for_day(d)
	var reg: Dictionary = _get_region()
	var cnt := int(ceil(float(base) * float(reg.get("wave_mult", 1.0))))
	if is_blood_moon_night(d):
		cnt = int(ceil(float(cnt) * float(balance.get_value("blood_moon", "wave_mult", 1.5))))
	elif is_rest_day(d):
		cnt = maxi(1, cnt - int(balance.get_value("blood_moon", "rest_day_wave_reduction", 2)))
	var wave_cap := int(balance.get_value("dokkaebi", "wave_cap", 20))
	return mini(cnt, wave_cap)


func get_variant_cfg(variant_id: String) -> Dictionary:
	var variants: Dictionary = balance.get_value("dokkaebi", "variants", {})
	return variants.get(variant_id, {})


func pick_dokkaebi_variant() -> String:
	var variants: Dictionary = balance.get_value("dokkaebi", "variants", {})
	var total_w := 0
	var candidates: Array = []
	for vid in variants.keys():
		var cfg: Dictionary = variants[vid]
		if day >= int(cfg.get("from_day", 1)):
			total_w += int(cfg.get("weight", 1))
			candidates.append(str(vid))
	if candidates.is_empty() or total_w <= 0:
		return "normal"
	var roll := randi_range(1, total_w)
	var acc := 0
	for vid in candidates:
		acc += int(variants[vid].get("weight", 1))
		if roll <= acc:
			return vid
	return "normal"


func get_unit_damage_mult() -> float:
	var m := 1.0
	if shrine_blessing:
		m *= float(balance.get_value("hidden_shrine", "permanent_damage_mult", 1.1))
	return m


func get_unit_cooldown_mult() -> float:
	var m := 1.0
	if shrine_blessing:
		m *= float(balance.get_value("hidden_shrine", "permanent_cooldown_mult", 0.9))
	if morale_timer > 0.0:
		m *= float(balance.get_value("hidden_shrine", "morale_cooldown_mult", 0.7))
	return m


# =========================================================
# Sprint 11: Procedural audio (SFX + Day/Night BGM)
# =========================================================
func _mix_new(dur: float, parts: Array) -> PackedFloat32Array:
	var n := int(dur * float(AUDIO_RATE))
	var buf := PackedFloat32Array()
	buf.resize(n)
	for p in parts:
		var src: PackedFloat32Array = p[0]
		_mix_into(buf, src, int(float(p[1]) * float(AUDIO_RATE)))
	return buf


func _mix_into(dst: PackedFloat32Array, src: PackedFloat32Array, offset: int, gain: float = 1.0) -> void:
	for i in range(src.size()):
		var j := offset + i
		if j < 0:
			continue
		if j >= dst.size():
			break
		dst[j] += src[i] * gain


func _synth_tone(freq: float, dur: float, amp: float, decay: float, kind: String = "sine") -> PackedFloat32Array:
	var n := int(dur * float(AUDIO_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	var dt := TAU * freq / float(AUDIO_RATE)
	for i in range(n):
		var t := float(i) / float(AUDIO_RATE)
		var env := exp(-decay * t)
		var s := 0.0
		match kind:
			"square":
				s = 1.0 if sin(phase) >= 0.0 else -1.0
			"triangle":
				s = 2.0 / PI * asin(sin(phase))
			"pluck":
				s = sin(phase) * 0.72 + sin(phase * 2.0) * 0.20 * exp(-decay * 1.6 * t) + sin(phase * 3.0) * 0.08 * exp(-decay * 2.6 * t)
			_:
				s = sin(phase)
		out[i] = s * env * amp
		phase += dt
	return out


func _synth_noise(dur: float, amp: float, decay: float, lowpass: float = 0.0) -> PackedFloat32Array:
	var n := int(dur * float(AUDIO_RATE))
	var out := PackedFloat32Array()
	out.resize(n)
	var seed_v := 12345
	var lp := 0.0
	for i in range(n):
		seed_v = (seed_v * 1103515245 + 12345) & 0x7fffffff
		var r := float(seed_v) / float(0x7fffffff) * 2.0 - 1.0
		if lowpass > 0.0:
			lp = lerpf(lp, r, clampf(1.0 - lowpass, 0.02, 1.0))
			r = lp
		var t := float(i) / float(AUDIO_RATE)
		out[i] = r * exp(-decay * t) * amp
	return out


func _make_wav(samples: PackedFloat32Array, loop: bool = false) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = AUDIO_RATE
	wav.stereo = false
	var n := samples.size()
	var bytes := PackedByteArray()
	bytes.resize(n * 2)
	for i in range(n):
		var v := clampf(samples[i], -1.0, 1.0)
		bytes.encode_s16(i * 2, int(round(v * 32000.0)))
	wav.data = bytes
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = n
	else:
		wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	return wav


func _build_sfx() -> void:
	sfx_streams.clear()
	# coin: bright two-blip jingle
	sfx_streams["coin"] = _make_wav(_mix_new(0.30, [
		[_synth_tone(1760.0, 0.08, 0.50, 26.0), 0.0],
		[_synth_tone(2349.0, 0.15, 0.42, 20.0), 0.07],
	]))
	# build: hammer thud x2
	sfx_streams["build"] = _make_wav(_mix_new(0.36, [
		[_synth_tone(150.0, 0.12, 0.80, 28.0), 0.0],
		[_synth_noise(0.06, 0.45, 60.0), 0.0],
		[_synth_tone(118.0, 0.14, 0.70, 26.0), 0.13],
		[_synth_noise(0.06, 0.40, 60.0), 0.13],
	]))
	# bow: plucked string twang
	sfx_streams["bow"] = _make_wav(_mix_new(0.24, [
		[_synth_tone(520.0, 0.17, 0.55, 34.0, "pluck"), 0.0],
		[_synth_noise(0.05, 0.30, 80.0), 0.0],
	]))
	# cannon: low boom
	sfx_streams["cannon"] = _make_wav(_mix_new(0.56, [
		[_synth_tone(68.0, 0.50, 0.95, 9.0), 0.0],
		[_synth_noise(0.36, 0.50, 12.0, 0.85), 0.0],
		[_synth_tone(122.0, 0.30, 0.38, 14.0), 0.0],
	]))
	# hit: short square thump
	sfx_streams["hit"] = _make_wav(_mix_new(0.16, [
		[_synth_tone(190.0, 0.14, 0.55, 30.0, "square"), 0.0],
		[_synth_noise(0.05, 0.25, 70.0), 0.0],
	]))
	# night gong (low, dark)
	sfx_streams["gong_night"] = _make_wav(_mix_new(1.15, [
		[_synth_tone(98.0, 1.08, 0.52, 4.2), 0.0],
		[_synth_tone(147.0, 1.05, 0.30, 4.6), 0.0],
		[_synth_tone(196.0, 0.92, 0.20, 5.5), 0.0],
		[_synth_noise(0.08, 0.32, 40.0), 0.0],
	]))
	# dawn gong (brighter)
	sfx_streams["gong_dawn"] = _make_wav(_mix_new(1.15, [
		[_synth_tone(220.0, 1.08, 0.44, 4.0), 0.0],
		[_synth_tone(330.0, 1.00, 0.28, 4.4), 0.0],
		[_synth_tone(440.0, 0.90, 0.18, 5.0), 0.0],
		[_synth_noise(0.08, 0.28, 40.0), 0.0],
	]))
	# win / lose arpeggios (pentatonic)
	var win_notes := [392.0, 440.0, 523.25, 587.33, 659.25, 783.99]
	var win_parts: Array = []
	for i in range(win_notes.size()):
		win_parts.append([_synth_tone(float(win_notes[i]), 0.45, 0.38, 6.0, "pluck"), 0.11 * float(i)])
	sfx_streams["win"] = _make_wav(_mix_new(1.15, win_parts))
	var lose_notes := [440.0, 392.0, 329.63, 293.66, 220.0]
	var lose_parts: Array = []
	for i in range(lose_notes.size()):
		lose_parts.append([_synth_tone(float(lose_notes[i]), 0.52, 0.40, 5.0, "pluck"), 0.14 * float(i)])
	sfx_streams["lose"] = _make_wav(_mix_new(1.25, lose_parts))


func _synth_bgm(events: Array, total_beats: float, beat_sec: float, drone_freqs: Array, wind_amp: float) -> PackedFloat32Array:
	var dur := total_beats * beat_sec
	var n := int(dur * float(AUDIO_RATE))
	var buf := PackedFloat32Array()
	buf.resize(n)
	# plucked melody notes (가야금 느낌)
	for ev in events:
		var f := float(ev[1])
		var start := int(float(ev[0]) * beat_sec * float(AUDIO_RATE))
		var dur_s := float(ev[2]) * beat_sec
		var amp := float(ev[3]) if ev.size() > 3 else 0.34
		var note := _synth_tone(f, dur_s + 0.35, amp, 4.4, "pluck")
		_mix_into(buf, note, start)
		if f > 300.0:
			_mix_into(buf, _synth_tone(f * 0.5, dur_s + 0.5, amp * 0.32, 3.6, "sine"), start)
	# drone pad (integer cycles so the loop is seamless)
	for df in drone_freqs:
		var f2 := float(df)
		var cycles := maxf(1.0, round(f2 * dur))
		var w := TAU * cycles / float(n)
		var ph := 0.0
		for i in range(n):
			var t := float(i) / float(AUDIO_RATE)
			var trem := 0.55 + 0.25 * sin(TAU * 0.11 * t)
			buf[i] += sin(ph) * 0.075 * trem
			ph += w
	# wind / night breeze (low-passed noise swell)
	if wind_amp > 0.0:
		var seed_v := 98765
		var lp := 0.0
		for i in range(n):
			seed_v = (seed_v * 1103515245 + 12345) & 0x7fffffff
			var r := float(seed_v) / float(0x7fffffff) * 2.0 - 1.0
			lp = lerpf(lp, r, 0.02)
			var t2 := float(i) / float(AUDIO_RATE)
			buf[i] += lp * wind_amp * (0.5 + 0.5 * sin(TAU * 0.07 * t2))
	# normalize
	var peak := 0.0
	for i in range(n):
		peak = maxf(peak, absf(buf[i]))
	if peak > 0.92:
		var k := 0.92 / peak
		for i in range(n):
			buf[i] *= k
	return buf


func _build_bgm() -> void:
	# 낮: 평조 (G4 A4 C5 D5 E5) — 맑고 서정적인 가야금 아르페지오, 72 BPM
	var day_notes := [
		[0.0, 392.0, 1.0], [1.0, 440.0, 1.0], [2.0, 523.25, 1.5], [3.5, 440.0, 0.5],
		[4.0, 587.33, 1.0], [5.0, 523.25, 1.0], [6.0, 440.0, 1.8],
		[8.0, 659.25, 1.0], [9.0, 587.33, 1.0], [10.0, 523.25, 1.5], [11.5, 587.33, 0.5],
		[12.0, 783.99, 1.0], [13.0, 659.25, 1.0], [14.0, 523.25, 1.0], [15.0, 392.0, 0.9],
		[0.0, 196.0, 2.0, 0.20], [4.0, 261.63, 2.0, 0.18], [8.0, 196.0, 2.0, 0.20], [12.0, 293.66, 2.0, 0.18],
	]
	bgm_day_stream = _make_wav(_synth_bgm(day_notes, 16.0, 60.0 / 72.0, [196.0, 293.66], 0.0), true)
	# 밤: 계면조 (A3 C4 D4 E4 G4) — 낮은 음역의 고요하고 긴장감 있는 선율 + 바람, 52 BPM
	var night_notes := [
		[0.0, 220.0, 2.0], [2.0, 261.63, 1.0], [3.0, 293.66, 1.0],
		[4.0, 329.63, 2.0], [6.0, 293.66, 1.8],
		[8.0, 261.63, 1.5], [9.5, 220.0, 2.4],
		[12.0, 196.0, 2.0], [14.0, 220.0, 1.8],
		[0.0, 110.0, 3.0, 0.26], [8.0, 164.81, 3.0, 0.22],
	]
	bgm_night_stream = _make_wav(_synth_bgm(night_notes, 16.0, 60.0 / 52.0, [110.0, 164.81], 0.09), true)


func _build_all_audio() -> void:
	if audio_built:
		return
	_build_sfx()
	_build_bgm()
	audio_built = true


func unlock_audio() -> void:
	if audio_unlocked:
		return
	_build_all_audio()
	audio_unlocked = true
	if bgm_player == null and not is_headless_test:
		return
	_update_bgm_for_phase(true)
	_apply_audio_volume()


func _update_bgm_for_phase(force: bool = false) -> void:
	if bgm_player == null or not audio_unlocked:
		return
	var want := "night" if (phase == Phase.NIGHT or phase == Phase.DUSK_WARNING) else "day"
	if not force and want == bgm_current and bgm_player.playing:
		return
	bgm_current = want
	bgm_player.stream = bgm_night_stream if want == "night" else bgm_day_stream
	if bgm_player.stream != null:
		bgm_player.play()


func get_volume_linear() -> float:
	if sfx_muted:
		return 0.0
	var steps: Array = balance.get_value("audio", "volume_steps", [0.0, 0.35, 0.7, 1.0])
	var i := clampi(volume_step, 0, steps.size() - 1)
	return float(steps[i])


func _apply_audio_volume() -> void:
	var v := get_volume_linear()
	if bgm_player != null:
		bgm_player.volume_db = linear_to_db(maxf(0.0001, v * 0.70))
	for p in sfx_players:
		p.volume_db = linear_to_db(maxf(0.0001, v * 0.90))
	_update_audio_button_labels()


func toggle_mute() -> bool:
	sfx_muted = not sfx_muted
	_apply_audio_volume()
	return sfx_muted


func cycle_volume() -> int:
	var steps: Array = balance.get_value("audio", "volume_steps", [0.0, 0.35, 0.7, 1.0])
	volume_step = (volume_step + 1) % steps.size()
	_apply_audio_volume()
	return volume_step


func get_volume_label() -> String:
	var names := ["끔", "낮음", "중간", "높음"]
	return str(names[clampi(volume_step, 0, names.size() - 1)])


func _update_audio_button_labels() -> void:
	if btn_mute != null:
		btn_mute.text = "소리: 끔" if (sfx_muted or volume_step == 0) else "소리: 켬"
	if btn_volume != null:
		btn_volume.text = "음량: %s" % get_volume_label()


func play_sfx(sfx_name: String) -> void:
	if is_headless_test or sfx_muted or volume_step <= 0:
		return
	if not audio_unlocked:
		return
	if not sfx_streams.has(sfx_name) or sfx_players.is_empty():
		return
	var p: AudioStreamPlayer = sfx_players[sfx_next_player]
	sfx_next_player = (sfx_next_player + 1) % sfx_players.size()
	p.stream = sfx_streams[sfx_name]
	p.play()
	sfx_play_count += 1


func drop_coin() -> bool:
	if is_game_over or is_victory or king_coins <= 0:
		return false
	king_coins -= 1
	has_dropped_once = true
	drop_fx_list.append({"x": king_x, "age": 0.0})
	_spawn_particles("spark", king_x, 3)
	play_sfx("coin")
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

	# Hidden piece 2: 오래된 성황당 (영구 축복 + 일시 사기)
	if not hidden_shrine.is_empty() and not bool(hidden_shrine.get("opened", false)) and absf(float(hidden_shrine["x"]) - cx) <= 55.0:
		hidden_shrine["coins"] = int(hidden_shrine["coins"]) + 1
		coin["claimed"] = true
		play_sfx("coin")
		_spawn_particles("coin", cx, 3)
		if int(hidden_shrine["coins"]) >= int(hidden_shrine["cost"]):
			hidden_shrine["opened"] = true
			shrine_blessing = true
			morale_timer = float(balance.get_value("hidden_shrine", "morale_sec", 15.0))
			add_banner("오래된 성황당 축복! 전 유닛 공격력 +10% · 공격속도 향상", 3.5)
			_spawn_particles("spark", cx, 18)
			_autosave("hidden_shrine_opened")
		return

	# Town center upgrade (본진: 모닥불 -> 궁궐 문 -> 궁궐)
	if can_upgrade_town() and absf(float(town_center["x"]) - cx) <= 55.0:
		var next_t := get_town_tier() + 1
		var cost_t := get_town_upgrade_cost(next_t)
		town_center["coins"] = int(town_center["coins"]) + 1
		coin["claimed"] = true
		play_sfx("coin")
		_spawn_particles("coin", cx, 3)
		if int(town_center["coins"]) >= cost_t:
			town_center["coins"] = 0
			town_center["tier"] = next_t
			add_banner("본진 성장: %s! %s" % [_town_label(next_t), _town_unlock_text(next_t)], 3.0)
			_spawn_particles("build", cx, 16)
			play_sfx("build")
			_autosave("build_town_t%d" % next_t)
		return

	# Fire cart site (화차 -> 신기전)
	for fc in fire_carts:
		if absf(float(fc["x"]) - cx) <= 55.0:
			var ft := int(fc["tier"])
			var next_ft := ft + 1
			var tiers: Array = balance.get_value("fire_cart", "tiers", [])
			if next_ft < tiers.size() and is_fire_cart_unlocked(next_ft):
				var cost_f := get_fire_cart_cost(next_ft)
				fc["coins"] = int(fc["coins"]) + 1
				coin["claimed"] = true
				play_sfx("coin")
				_spawn_particles("coin", cx, 3)
				if int(fc["coins"]) >= cost_f:
					fc["coins"] = 0
					fc["tier"] = next_ft
					fc["attack_timer"] = 0.0
					var flbl := str(tiers[next_ft].get("label", "화차"))
					add_banner("%s 설치 완료!" % flbl, 2.5)
					_spawn_particles("build", cx, 12)
					play_sfx("build")
					_autosave("build_fire_cart_%s_t%d" % [fc["id"], next_ft])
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
			if tier < 3 and can_upgrade_wall_to(tier + 1):
				var next_cost := _get_wall_upgrade_cost(tier + 1)
				w["coins"] = int(w["coins"]) + 1
				coin["claimed"] = true
				play_sfx("coin")
				_spawn_particles("coin", cx, 3)
				if int(w["coins"]) >= next_cost:
					w["coins"] = 0
					w["tier"] = tier + 1
					var hp_arr: Array = balance.get_value("walls", "hp_by_tier", [0, 30, 70, 140])
					w["max_hp"] = float(hp_arr[tier + 1])
					w["hp"] = float(w["max_hp"])
					_spawn_particles("build", cx, 10)
					play_sfx("build")
					_autosave("build_wall_%s_t%d" % [w["id"], int(w["tier"])])
				return

	# Upgrade tower (망루 Lv.1 3엽전 -> Lv.2 4엽전, 본진 2단계 필요)
	for t in towers:
		var ttier := int(t["tier"])
		if absf(float(t["x"]) - cx) <= 50.0 and ttier < 2 and can_upgrade_tower_to(ttier + 1):
			var tcost := int(balance.get_value("costs", "tower_tier_2", 4)) if ttier == 1 else int(balance.get_value("costs", "tower_tier_1", 3))
			t["coins"] = int(t["coins"]) + 1
			coin["claimed"] = true
			play_sfx("coin")
			_spawn_particles("coin", cx, 3)
			if int(t["coins"]) >= tcost:
				t["coins"] = 0
				t["tier"] = ttier + 1
				t["attack_timer"] = 0.0
				add_banner("망루 강화 완료! (Lv.%d)" % (ttier + 1), 2.5)
				_spawn_particles("build", cx, 10)
				play_sfx("build")
				_autosave("build_tower_%s_t%d" % [t["id"], ttier + 1])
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
		var all_destroyed := true
		for pp in portals:
			if not pp.get("destroyed", false):
				all_destroyed = false
		if all_destroyed:
			_trigger_victory()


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
	if mount_id == "cheongryong":
		var cfg: Dictionary = balance.data.get("mounts", {}).get("cheongryong", {})
		if not cheongryong_unlocked:
			var req_tier := int(cfg.get("required_town_tier", 2))
			if get_town_tier() < req_tier:
				return false
			var cost2 := int(cfg.get("unlock_cost", balance.get_value("costs", "mount_cheongryong", 8)))
			if king_coins < cost2:
				return false
			king_coins -= cost2
			cheongryong_unlocked = true
			_autosave("unlock_cheongryong")
		_apply_mount_stats("cheongryong")
		add_banner("청룡 탑승! 특수능력: 천둥 포효", 2.5)
		return true
	return false


func use_mount_special() -> Dictionary:
	if current_mount == "cheongryong":
		if mount_stamina < 40.0:
			return {"ok": false, "reason": "low_stamina"}
		mount_stamina -= 40.0
		var cr_cfg: Dictionary = balance.data.get("mounts", {}).get("cheongryong", {})
		var cr_rng := float(cr_cfg.get("special_range", 260.0))
		var cr_dmg := float(cr_cfg.get("special_damage", 4.0))
		var cr_hits := 0
		for i in range(dokkaebis.size() - 1, -1, -1):
			if absf(float(dokkaebis[i]["x"]) - king_x) <= cr_rng:
				dokkaebis[i]["hp"] = float(dokkaebis[i]["hp"]) - cr_dmg
				cr_hits += 1
				if float(dokkaebis[i]["hp"]) <= 0.0:
					dokkaebis.remove_at(i)
					night_dokkaebi_defeated += 1
					total_dokkaebi_defeated += 1
					king_coins = mini(king_max_coins, king_coins + 1)
					night_coins_earned += 1
		_add_fx("cannon", king_x, king_x + 40.0, 0.35)
		_spawn_particles("fire", king_x, 10)
		play_sfx("cannon")
		return {"ok": true, "special": "천둥 포효", "hits": cr_hits}
	if current_mount == "haetae":
		if mount_stamina < 30.0:
			return {"ok": false, "reason": "low_stamina"}
		mount_stamina -= 30.0
		var rng := float(balance.data.get("mounts", {}).get("haetae", {}).get("special_range", 200.0))
		var dmg := float(balance.data.get("mounts", {}).get("haetae", {}).get("special_damage", 2.0)) * get_unit_damage_mult()
		var hits := 0
		for i in range(dokkaebis.size() - 1, -1, -1):
			if absf(float(dokkaebis[i]["x"]) - king_x) <= rng:
				dokkaebis[i]["hp"] = float(dokkaebis[i]["hp"]) - dmg
				hits += 1
				if float(dokkaebis[i]["hp"]) <= 0.0:
					dokkaebis.remove_at(i)
					night_dokkaebi_defeated += 1
					total_dokkaebi_defeated += 1
					king_coins = mini(king_max_coins, king_coins + 1)
					night_coins_earned += 1
		return {"ok": true, "special": "화염 포효", "hits": hits}
	if mount_stamina < 20.0:
		return {"ok": false, "reason": "low_stamina"}
	mount_stamina -= 20.0
	king_x = clampf(king_x + king_facing * 90.0, world_min_x + 40.0, world_max_x - 40.0)
	return {"ok": true, "special": "질주"}


# =========================================================
# Sprint 12: 화포장 (Fire Master), 저잣거리 주사위 (Dice Board)
# =========================================================
func can_recruit_fire_master() -> bool:
	if bool(fire_master.get("unlocked", false)):
		return false
	if get_town_tier() < int(balance.get_value("fire_master", "required_town_tier", 2)):
		return false
	return king_coins >= int(balance.get_value("fire_master", "cost", 8))


func recruit_fire_master() -> bool:
	if not can_recruit_fire_master():
		return false
	king_coins -= int(balance.get_value("fire_master", "cost", 8))
	fire_master["unlocked"] = true
	fire_master["x"] = float(balance.get_value("fire_master", "post_x", -230.0))
	fire_master["attack_timer"] = 0.0
	add_banner("화포장 영입! 밤마다 범위 화포로 도깨비를 포격합니다.", 3.0)
	_spawn_particles("build", float(fire_master["x"]), 12)
	play_sfx("build")
	_autosave("recruit_fire_master")
	return true


func _update_fire_master(delta: float) -> void:
	if not bool(fire_master.get("unlocked", false)):
		return
	var spd := float(balance.get_value("fire_master", "speed", 120.0))
	var dmg := float(balance.get_value("fire_master", "attack_damage", 1.8)) * get_unit_damage_mult()
	var rng := float(balance.get_value("fire_master", "attack_range", 320.0))
	var radius := float(balance.get_value("fire_master", "attack_radius", 90.0))
	var cd := float(balance.get_value("fire_master", "attack_cooldown_sec", 2.6)) * get_unit_cooldown_mult()
	var fx := float(fire_master["x"])
	fire_master["attack_timer"] = maxf(0.0, float(fire_master.get("attack_timer", 0.0)) - delta)
	if phase == Phase.NIGHT:
		var wi := _find_weakest_wall_idx()
		var target_x := float(walls[wi]["x"]) * 0.8
		fire_master["x"] = move_toward(fx, target_x, spd * delta)
	else:
		var follow_x := king_x + king_facing * 64.0
		fire_master["x"] = move_toward(fx, follow_x, spd * delta)
	fx = float(fire_master["x"])
	if float(fire_master["attack_timer"]) <= 0.0:
		var e_idx := _find_closest_dokkaebi(fx, rng)
		if e_idx != -1:
			fire_master["attack_timer"] = cd
			var tx := float(dokkaebis[e_idx]["x"])
			_add_fx("cannon", fx, tx, 0.45)
			play_sfx("cannon")
			_spawn_particles("fire", tx, 8)
			for i in range(dokkaebis.size() - 1, -1, -1):
				if absf(float(dokkaebis[i]["x"]) - tx) <= radius:
					dokkaebis[i]["hp"] = float(dokkaebis[i]["hp"]) - dmg
					if float(dokkaebis[i]["hp"]) <= 0.0:
						dokkaebis.remove_at(i)
						night_dokkaebi_defeated += 1
						total_dokkaebi_defeated += 1
						king_coins = mini(king_max_coins, king_coins + 1)
						night_coins_earned += 1


func can_roll_dice() -> bool:
	if is_game_over or is_victory:
		return false
	if dice_board.is_empty():
		return false
	if int(dice_board.get("rolls_today", 0)) >= int(dice_board.get("daily_limit", 5)):
		return false
	if float(dice_board.get("cooldown_left", 0.0)) > 0.0:
		return false
	if king_coins < int(dice_board.get("cost", 2)):
		return false
	return true


func roll_dice(forced_outcome_id: String = "") -> Dictionary:
	if not can_roll_dice():
		return {"ok": false, "reason": "limit_cooldown_or_insufficient_coins"}
	var cost := int(dice_board.get("cost", 2))
	king_coins -= cost
	dice_board["rolls_today"] = int(dice_board["rolls_today"]) + 1
	dice_board["total_rolled"] = int(dice_board.get("total_rolled", 0)) + 1
	dice_board["cooldown_left"] = float(dice_board.get("cooldown_sec", 8.0))
	var table: Array = balance.get_value("dice_board", "loot_table", [])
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
		chosen = {"id": "dud", "label": "꽝", "coin_value": 0}
	var payout := int(chosen.get("coin_value", 0))
	var added := add_yeopjeon(payout)
	if payout - added > 0:
		vault_coins += payout - added
	dice_board["last_outcome"] = str(chosen.get("id", ""))
	last_dice_result = "주사위: %s" % str(chosen.get("label", ""))
	add_banner(last_dice_result, 2.0)
	play_sfx("coin" if payout > 0 else "hit")
	if payout > 0:
		_spawn_particles("coin", float(dice_board.get("x", 680.0)), 6)
	return {"ok": true, "outcome": chosen, "payout": payout}


func get_dice_expected_value() -> float:
	var table: Array = balance.get_value("dice_board", "loot_table", [])
	var total_w := 0.0
	var weighted_sum := 0.0
	for entry in table:
		var w := float(entry.get("weight", 0))
		total_w += w
		weighted_sum += w * float(entry.get("coin_value", 0))
	if total_w <= 0.0:
		return 0.0
	return weighted_sum / total_w


func _get_wall_upgrade_cost(target_tier: int) -> int:
	match target_tier:
		1: return int(balance.get_value("costs", "wall_tier_1", 1))
		2: return int(balance.get_value("costs", "wall_tier_2", 3))
		3: return int(balance.get_value("costs", "wall_tier_3", 8))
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
			wildlife_respawn_timer = get_wildlife_respawn_interval()
			if wildlife.size() < 4:
				var kind := "deer" if (wildlife.size() % 2 == 1) else "rabbit"
				var x_pos := -460.0 if wildlife.size() % 2 == 0 else 480.0
				_spawn_wildlife(kind, x_pos)

	for w in wildlife:
		var wx := float(w["x"]) + float(w["dir"]) * float(w["speed"]) * delta
		if absf(wx - float(w["home_x"])) > 90.0:
			w["dir"] = -float(w["dir"])
		w["x"] = clampf(wx, world_min_x + 120.0, world_max_x - 120.0)


func _update_towers(delta: float) -> void:
	var dmg_arr: Array = balance.get_value("towers", "damage_by_tier", [0, 1.0, 1.6])
	var rng_arr: Array = balance.get_value("towers", "range_by_tier", [0, 280.0, 330.0])
	var cd_arr: Array = balance.get_value("towers", "cooldown_by_tier", [0, 1.4, 1.1])
	for t in towers:
		var tier := int(t["tier"])
		if tier <= 0:
			continue
		var idx := clampi(tier, 0, dmg_arr.size() - 1)
		var tx := float(t["x"])
		t["attack_timer"] = maxf(0.0, float(t.get("attack_timer", 0.0)) - delta)
		var e_idx := _find_closest_dokkaebi(tx, float(rng_arr[idx]))
		if e_idx != -1 and float(t["attack_timer"]) <= 0.0:
			t["attack_timer"] = float(cd_arr[idx]) * get_unit_cooldown_mult()
			var target_x := float(dokkaebis[e_idx]["x"])
			dokkaebis[e_idx]["hp"] = float(dokkaebis[e_idx]["hp"]) - float(dmg_arr[idx]) * get_unit_damage_mult()
			_add_fx("arrow", tx, target_x, 0.22)
			play_sfx("bow")
			if float(dokkaebis[e_idx]["hp"]) <= 0.0:
				dokkaebis.remove_at(e_idx)
				night_dokkaebi_defeated += 1
				total_dokkaebi_defeated += 1
				king_coins = mini(king_max_coins, king_coins + 1)
				night_coins_earned += 1
				_spawn_particles("hit", target_x, 5)


func _update_fire_carts(delta: float) -> void:
	if phase != Phase.NIGHT:
		return
	for fc in fire_carts:
		var tier := int(fc["tier"])
		if tier <= 0:
			continue
		var cfg := get_fire_cart_tier_cfg(tier)
		var rng := float(cfg.get("range", 380.0))
		var radius := float(cfg.get("radius", 120.0))
		var dmg := float(cfg.get("damage", 2.0)) * get_unit_damage_mult()
		var cd := float(cfg.get("cooldown_sec", 3.0)) * get_unit_cooldown_mult()
		fc["attack_timer"] = maxf(0.0, float(fc.get("attack_timer", 0.0)) - delta)
		if float(fc["attack_timer"]) > 0.0:
			continue
		var target_idx := _find_closest_dokkaebi(float(fc["x"]), rng)
		if target_idx == -1:
			continue
		fc["attack_timer"] = cd
		var target_x := float(dokkaebis[target_idx]["x"])
		_add_fx("cannon", float(fc["x"]), target_x, 0.5)
		play_sfx("cannon")
		_spawn_particles("fire", target_x, 12)
		for i in range(dokkaebis.size() - 1, -1, -1):
			if absf(float(dokkaebis[i]["x"]) - target_x) <= radius:
				dokkaebis[i]["hp"] = float(dokkaebis[i]["hp"]) - dmg
				if float(dokkaebis[i]["hp"]) <= 0.0:
					dokkaebis.remove_at(i)
					night_dokkaebi_defeated += 1
					total_dokkaebi_defeated += 1
					king_coins = mini(king_max_coins, king_coins + 1)
					night_coins_earned += 1


func _add_fx(kind: String, x1: float, x2: float, life: float) -> void:
	battle_fx.append({"kind": kind, "x1": x1, "x2": x2, "age": 0.0, "life": maxf(0.05, life)})
	if battle_fx.size() > 40:
		battle_fx.remove_at(0)


func _spawn_particles(kind: String, x: float, count: int) -> void:
	var max_p := 180
	for i in range(count):
		if particles.size() >= max_p:
			break
		var ang := float((i * 47) % 360) * 0.01745
		var spd := 26.0 + float((i * 13) % 30)
		var col := Color(1.0, 0.86, 0.32)
		var life := 0.5
		var size := 4.0
		match kind:
			"coin":
				col = Color(1.0, 0.86, 0.32)
				spd = 30.0 + float((i * 11) % 24)
				life = 0.45
				size = 3.0
			"build":
				col = Color(0.86, 0.78, 0.62)
				spd = 34.0 + float((i * 17) % 26)
				life = 0.6
				size = 4.0
			"hit":
				col = Color(1.0, 0.48, 0.36)
				spd = 40.0 + float((i * 19) % 30)
				life = 0.35
				size = 3.0
			"fire":
				col = Color(1.0, 0.58, 0.16) if i % 2 == 0 else Color(1.0, 0.86, 0.36)
				spd = 46.0 + float((i * 23) % 40)
				life = 0.55
				size = 5.0
			"spark":
				col = Color(1.0, 0.92, 0.6)
				spd = 22.0 + float((i * 7) % 22)
				life = 0.8
				size = 2.5
		particles.append({
			"x": x + cos(ang) * 6.0,
			"y": ground_y - 26.0 - float((i * 5) % 18),
			"vx": cos(ang) * spd,
			"vy": -absf(sin(ang)) * spd * 1.6 - 24.0,
			"life": life,
			"max_life": life,
			"color": col,
			"size": size,
		})


func _update_fx(delta: float) -> void:
	for i in range(battle_fx.size() - 1, -1, -1):
		battle_fx[i]["age"] = float(battle_fx[i]["age"]) + delta
		if float(battle_fx[i]["age"]) >= float(battle_fx[i]["life"]):
			battle_fx.remove_at(i)
	for i in range(particles.size() - 1, -1, -1):
		var p: Dictionary = particles[i]
		p["life"] = float(p["life"]) - delta
		if float(p["life"]) <= 0.0:
			particles.remove_at(i)
			continue
		p["x"] = float(p["x"]) + float(p["vx"]) * delta
		p["y"] = float(p["y"]) + float(p["vy"]) * delta
		p["vy"] = float(p["vy"]) + 150.0 * delta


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
	var farm_interval := get_farm_interval()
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
						dokkaebis[enemy_idx]["hp"] = float(dokkaebis[enemy_idx]["hp"]) - archer_dmg * get_unit_damage_mult()
						u["attack_timer"] = archer_cd * get_unit_cooldown_mult()
						play_sfx("bow")
						if float(dokkaebis[enemy_idx]["hp"]) <= 0.0:
							dokkaebis.remove_at(enemy_idx)
							night_dokkaebi_defeated += 1
							total_dokkaebi_defeated += 1
							king_coins = mini(king_max_coins, king_coins + 1)
							night_coins_earned += 1
							_spawn_particles("hit", ux, 4)
				elif phase == Phase.DAY or phase == Phase.DUSK_WARNING:
					var w_idx := _find_closest_wildlife(ux, 650.0)
					if w_idx != -1:
						var wx := float(wildlife[w_idx]["x"])
						var dist := absf(wx - ux)
						if dist <= archer_range:
							if float(u["attack_timer"]) <= 0.0:
								wildlife[w_idx]["hp"] = float(wildlife[w_idx]["hp"]) - archer_dmg * get_unit_damage_mult()
								u["attack_timer"] = archer_cd * get_unit_cooldown_mult()
								play_sfx("bow")
								if float(wildlife[w_idx]["hp"]) <= 0.0:
									var reward := get_hunt_reward(int(wildlife[w_idx]["reward"]))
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
								u["attack_timer"] = off_cd * get_unit_cooldown_mult()
								damage_portal(squad_target_portal_idx, off_dmg * get_unit_damage_mult())
								play_sfx("bow")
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
		dokkaebis[target_e]["hp"] = float(dokkaebis[target_e]["hp"]) - dmg * get_unit_damage_mult()
		general["attack_timer"] = atk_cd * get_unit_cooldown_mult()
		play_sfx("bow")
		if float(dokkaebis[target_e]["hp"]) <= 0.0:
			dokkaebis.remove_at(target_e)
			night_dokkaebi_defeated += 1
			total_dokkaebi_defeated += 1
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
	var base_dmg := float(balance.get_value("dokkaebi", "attack_damage", 6))
	var base_cd := float(balance.get_value("dokkaebi", "attack_cooldown_sec", 1.1))
	var base_spd := get_dokkaebi_speed()

	for i in range(dokkaebis.size() - 1, -1, -1):
		var e: Dictionary = dokkaebis[i]
		var dmg := base_dmg * float(e.get("damage_mult", 1.0))
		var wall_dmg := dmg * float(e.get("wall_damage_mult", 1.0))
		var cd := base_cd * float(e.get("cd_mult", 1.0))
		var spd := base_spd * float(e.get("speed_mult", 1.0))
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
				walls[blocked_wall]["hp"] = maxf(0.0, float(walls[blocked_wall]["hp"]) - wall_dmg)
				play_sfx("hit")
				_spawn_particles("hit", float(walls[blocked_wall]["x"]), 4)
				if float(walls[blocked_wall]["hp"]) <= 0.0:
					walls[blocked_wall]["tier"] = 0
					walls[blocked_wall]["max_hp"] = 0.0
					add_banner("성벽이 무너졌습니다!", 2.0)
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
	hit_flash_timer = 0.35
	shake_timer = 0.32
	play_sfx("hit")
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
	if is_game_over:
		return
	is_game_over = true
	game_over_reason = reason
	game_over_triggered.emit(day, reason)
	play_sfx("lose")
	_show_result_overlay(false)


func _trigger_victory() -> void:
	if is_victory:
		return
	is_victory = true
	game_over_triggered.emit(day, "victory")
	play_sfx("win")
	_show_result_overlay(true)


func _enter_night() -> void:
	phase = Phase.NIGHT
	phase_timer = night_duration
	wave_spawn_queue = get_night_wave_count(day)
	wave_spawn_timer = 0.5
	night_dokkaebi_spawned = 0
	night_dokkaebi_defeated = 0
	night_coins_earned = 0
	brute_warned_tonight = false
	general["impulse_triggered"] = false
	if is_blood_moon_night():
		add_banner("붉은 달이 떴습니다! 강화된 도깨비 웨이브!", 3.5)
	phase_changed.emit(phase, day)
	play_sfx("gong_night")
	_autosave("night_start_d%d" % day)


func _enter_dawn_summary() -> void:
	phase = Phase.DAWN_SUMMARY
	phase_timer = dawn_summary_sec
	var extra_txt := ""
	if is_blood_moon_night():
		var bonus := int(balance.get_value("blood_moon", "next_day_bonus_coins", 3))
		var added := add_yeopjeon(bonus)
		vault_coins += bonus - added
		extra_txt = " | 붉은 달 보상 +%d엽전" % bonus
	last_dawn_summary = "%d일차 밤 정산: 처치 %d/%d, 획득 +%d엽전, 잔여 %d엽전%s" % [
		day, night_dokkaebi_defeated, night_dokkaebi_spawned, night_coins_earned, king_coins, extra_txt
	]
	dokkaebis.clear()
	phase_changed.emit(phase, day)
	play_sfx("gong_dawn")


func _enter_day() -> void:
	phase = Phase.DAY
	day += 1
	rest_day_today = is_rest_day(day)
	phase_timer = day_duration + (float(balance.get_value("blood_moon", "rest_day_day_sec_bonus", 20.0)) if rest_day_today else 0.0)
	dusk_triggered_today = false
	peddler["purchases_today"] = 0
	if not dice_board.is_empty():
		dice_board["rolls_today"] = 0
	if rest_day_today:
		add_banner("붉은 달이 지나간 휴식일 — 낮이 조금 더 깁니다.", 3.0)
	if is_winter() and not is_winter(day - 1):
		add_banner("겨울이 시작되었습니다 — 봄까지 엽전을 비축하세요!", 4.0)
	_apply_daily_upkeep()
	phase_changed.emit(phase, day)
	_autosave("day_start_d%d" % day)


func _serialize_state() -> Dictionary:
	return {
		"version": 2,
		"region_idx": region_idx,
		"day": day,
		"phase": int(phase),
		"phase_timer": phase_timer,
		"dusk_triggered_today": dusk_triggered_today,
		"king_x": king_x,
		"king_facing": king_facing,
		"king_coins": king_coins,
		"king_jades": king_jades,
		"pouch_tier": pouch_tier,
		"pouch_capacity": pouch_capacity,
		"vault_coins": vault_coins,
		"vault_jades": vault_jades,
		"has_royal_seal": has_royal_seal,
		"has_protection_talisman": has_protection_talisman,
		"walls": walls,
		"towers": towers,
		"shops": shops,
		"farm_plots": farm_plots,
		"hidden_tree": hidden_tree,
		"hidden_shrine": hidden_shrine,
		"peddler": peddler,
		"dice_board": dice_board,
		"town_center": town_center,
		"fire_carts": fire_carts,
		"portals": portals,
		"units": units,
		"current_mount": current_mount,
		"haetae_unlocked": haetae_unlocked,
		"cheongryong_unlocked": cheongryong_unlocked,
		"mount_stamina": mount_stamina,
		"general_x": float(general.get("x", 0.0)),
		"fire_master": fire_master,
		"rest_day_today": rest_day_today,
		"total_hunt_coins": total_hunt_coins,
		"total_farm_coins": total_farm_coins,
		"total_wildlife_hunted": total_wildlife_hunted,
		"total_dokkaebi_defeated": total_dokkaebi_defeated,
		"shrine_blessing": shrine_blessing,
		"morale_timer": morale_timer,
		"tutorial_step": tutorial_step,
		"sfx_muted": sfx_muted,
		"volume_step": volume_step,
	}


func _autosave(reason: String) -> void:
	autosave_events.append(reason)
	var payload := _serialize_state()
	payload["reason"] = reason
	var f := FileAccess.open(AUTOSAVE_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(payload))
		f.close()
	autosaved.emit(reason)


func has_save() -> bool:
	if not FileAccess.file_exists(AUTOSAVE_PATH):
		return false
	var raw := FileAccess.get_file_as_string(AUTOSAVE_PATH)
	var parsed: Variant = JSON.parse_string(raw)
	return parsed is Dictionary and (parsed as Dictionary).has("version")


func _merge_saved_dict(target: Dictionary, src: Variant) -> void:
	if not (src is Dictionary):
		return
	for k in (src as Dictionary).keys():
		var v: Variant = src[k]
		if v is float:
			if absf(float(v) - round(float(v))) < 0.000001:
				target[k] = int(round(float(v)))
			else:
				target[k] = float(v)
		else:
			target[k] = v


func load_game() -> bool:
	if not has_save():
		return false
	var raw := FileAccess.get_file_as_string(AUTOSAVE_PATH)
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return false
	var d: Dictionary = parsed
	_init_world(int(d.get("region_idx", 0)))
	day = int(d.get("day", 1))
	var ph := int(d.get("phase", 0))
	match ph:
		1: phase = Phase.DUSK_WARNING
		2: phase = Phase.NIGHT
		3: phase = Phase.DAWN_SUMMARY
		_: phase = Phase.DAY
	phase_timer = maxf(1.0, float(d.get("phase_timer", day_duration)))
	dusk_triggered_today = bool(d.get("dusk_triggered_today", false))
	king_x = float(d.get("king_x", 0.0))
	king_facing = float(d.get("king_facing", 1.0))
	king_coins = int(d.get("king_coins", 8))
	king_jades = int(d.get("king_jades", 0))
	pouch_tier = int(d.get("pouch_tier", 0))
	pouch_capacity = int(d.get("pouch_capacity", 20))
	king_max_coins = pouch_capacity
	vault_coins = int(d.get("vault_coins", 0))
	vault_jades = int(d.get("vault_jades", 0))
	has_royal_seal = bool(d.get("has_royal_seal", true))
	has_protection_talisman = bool(d.get("has_protection_talisman", false))
	rest_day_today = bool(d.get("rest_day_today", false))
	total_hunt_coins = int(d.get("total_hunt_coins", 0))
	total_farm_coins = int(d.get("total_farm_coins", 0))
	total_wildlife_hunted = int(d.get("total_wildlife_hunted", 0))
	total_dokkaebi_defeated = int(d.get("total_dokkaebi_defeated", 0))
	shrine_blessing = bool(d.get("shrine_blessing", false))
	morale_timer = float(d.get("morale_timer", 0.0))
	tutorial_step = int(d.get("tutorial_step", 0))
	if d.has("sfx_muted"):
		sfx_muted = bool(d.get("sfx_muted", false))
	if d.has("volume_step"):
		volume_step = int(d.get("volume_step", 2))
	if d.get("walls", []) is Array and (d["walls"] as Array).size() == walls.size():
		for i in range(walls.size()):
			var w: Dictionary = d["walls"][i]
			walls[i]["tier"] = int(w.get("tier", 0))
			walls[i]["hp"] = float(w.get("hp", 0.0))
			walls[i]["max_hp"] = float(w.get("max_hp", 0.0))
			walls[i]["coins"] = int(w.get("coins", 0))
	if d.get("towers", []) is Array and (d["towers"] as Array).size() == towers.size():
		for i in range(towers.size()):
			var t: Dictionary = d["towers"][i]
			towers[i]["tier"] = int(t.get("tier", 0))
			towers[i]["coins"] = int(t.get("coins", 0))
			towers[i]["attack_timer"] = float(t.get("attack_timer", 0.0))
	if d.get("shops", []) is Array and (d["shops"] as Array).size() == shops.size():
		for i in range(shops.size()):
			var s: Dictionary = d["shops"][i]
			shops[i]["stock"] = int(s.get("stock", 0))
	if d.get("farm_plots", []) is Array and (d["farm_plots"] as Array).size() == farm_plots.size():
		for i in range(farm_plots.size()):
			var fp: Dictionary = d["farm_plots"][i]
			farm_plots[i]["built"] = bool(fp.get("built", false))
			farm_plots[i]["coins"] = int(fp.get("coins", 0))
	if d.get("hidden_tree", {}) is Dictionary:
		var ht: Dictionary = d["hidden_tree"]
		hidden_tree["coins"] = int(ht.get("coins", 0))
		hidden_tree["opened"] = bool(ht.get("opened", false))
	_merge_saved_dict(hidden_shrine, d.get("hidden_shrine", {}))
	_merge_saved_dict(peddler, d.get("peddler", {}))
	_merge_saved_dict(dice_board, d.get("dice_board", {}))
	_merge_saved_dict(town_center, d.get("town_center", {}))
	if d.get("fire_carts", []) is Array and (d["fire_carts"] as Array).size() == fire_carts.size():
		for i in range(fire_carts.size()):
			var fc: Dictionary = d["fire_carts"][i]
			fire_carts[i]["tier"] = int(fc.get("tier", 0))
			fire_carts[i]["coins"] = int(fc.get("coins", 0))
			fire_carts[i]["attack_timer"] = float(fc.get("attack_timer", 0.0))
	# portals
	var reg: Dictionary = _get_region()
	var p_hp := float(reg.get("portal_hp", balance.get_value("portals", "hp", 60.0)))
	if d.get("portals", []) is Array and (d["portals"] as Array).size() == 2:
		for i in range(2):
			var p: Dictionary = d["portals"][i]
			portals[i]["hp"] = float(p.get("hp", p_hp))
			portals[i]["max_hp"] = float(p.get("max_hp", p_hp))
			portals[i]["destroyed"] = bool(p.get("destroyed", false))
	# units
	units.clear()
	if d.get("units", []) is Array:
		for u in d["units"]:
			units.append({
				"job": int(u.get("job", 0)),
				"x": float(u.get("x", 0.0)),
				"home_x": float(u.get("home_x", 0.0)),
				"work_timer": float(u.get("work_timer", 3.0)),
				"attack_timer": float(u.get("attack_timer", 0.0)),
			})
	# mount
	current_mount = str(d.get("current_mount", "horse"))
	if not balance.data.get("mounts", {}).has(current_mount):
		current_mount = "horse"
	haetae_unlocked = bool(d.get("haetae_unlocked", false))
	cheongryong_unlocked = bool(d.get("cheongryong_unlocked", false))
	_apply_mount_stats(current_mount)
	mount_stamina = clampf(float(d.get("mount_stamina", mount_max_stamina)), 0.0, mount_max_stamina)
	general["x"] = float(d.get("general_x", general.get("x", 0.0)))
	general["state"] = GeneralState.FOLLOW_KING
	general["bubble"] = ""
	general["target_wall_idx"] = -1
	if d.get("fire_master", {}) is Dictionary:
		var fm: Dictionary = d["fire_master"]
		fire_master["unlocked"] = bool(fm.get("unlocked", false))
		fire_master["x"] = float(fm.get("x", balance.get_value("fire_master", "post_x", -230.0)))
		fire_master["coins"] = int(fm.get("coins", 0))
		fire_master["attack_timer"] = 0.0
		fire_master["bubble"] = ""
	# 적 목록은 저장하지 않으므로 밤이면 웨이브를 새로 시작한다
	dokkaebis.clear()
	dropped_coins.clear()
	night_dokkaebi_spawned = 0
	night_dokkaebi_defeated = 0
	night_coins_earned = 0
	if phase == Phase.NIGHT:
		wave_spawn_queue = get_night_wave_count(day)
		wave_spawn_timer = 0.6
	elif phase == Phase.DAWN_SUMMARY:
		phase_timer = maxf(phase_timer, dawn_summary_sec)
	game_started = true
	_hide_overlays()
	return true


func _spawn_unit(job: Job, x_pos: float) -> void:
	units.append({
		"job": job,
		"x": x_pos,
		"home_x": x_pos,
		"work_timer": 3.0,
		"attack_timer": 0.0,
	})


func _spawn_dokkaebi(side: int, variant_id: String = "") -> void:
	var base_hp := float(balance.get_value("dokkaebi", "base_hp", 3))
	var per_day := float(balance.get_value("dokkaebi", "hp_per_day", 0.5))
	var hp := base_hp + float(day - 1) * per_day
	var vid := variant_id if variant_id != "" else pick_dokkaebi_variant()
	var vcfg := get_variant_cfg(vid)
	var reg: Dictionary = _get_region()
	var hp_mult := float(vcfg.get("hp_mult", 1.0)) * float(reg.get("dokkaebi_hp_mult", 1.0))
	if is_blood_moon_night():
		hp_mult *= float(balance.get_value("blood_moon", "hp_mult", 1.25))
	hp = hp * hp_mult
	var spawn_x := left_portal_x if side < 0 else right_portal_x
	dokkaebis.append({
		"side": side,
		"x": spawn_x,
		"hp": hp,
		"max_hp": hp,
		"attack_timer": 0.0,
		"variant": vid,
		"label": str(vcfg.get("label", "도깨비")),
		"speed_mult": float(vcfg.get("speed_mult", 1.0)),
		"damage_mult": float(vcfg.get("damage_mult", 1.0)),
		"cd_mult": float(vcfg.get("cd_mult", 1.0)),
		"wall_damage_mult": float(vcfg.get("wall_damage_mult", 1.0)),
	})
	if vid == "brute" and not brute_warned_tonight:
		brute_warned_tonight = true
		add_banner("거대 도깨비 출현! 성벽이 위험합니다!", 2.5)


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
	var region_name := str(_get_region().get("name", "한양 외곽"))
	return "%s · %d일차 · %s · %s (%.0f초)  |  엽전: %d/%d  |  어보: %s  |  부적: %s" % [
		region_name, day, get_season_name(), p_str, maxf(0.0, phase_timer), king_coins, king_max_coins, seal_str, tal_str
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
	elif is_victory:
		status_label.text = "승리: %s 지역 클리어!" % str(_get_region().get("name", ""))
	else:
		status_label.text = "방랑자 %d | 백성 %d | 활잡이 %d | 목수 %d | 농민 %d | 무관 %d | 도깨비 %d  |  본진 %d단계 · 군량 %d" % [
			count_units(Job.VAGRANT),
			count_units(Job.PEASANT),
			count_units(Job.ARCHER),
			count_units(Job.BUILDER),
			count_units(Job.FARMER),
			count_units(Job.OFFICER),
			dokkaebis.size(),
			get_town_tier(),
			get_daily_upkeep(),
		]
	if guide_label != null:
		var th := get_tutorial_hint()
		if th != "":
			if tutorial_step == 0:
				guide_label.text = "목표: 해가 지기 전에 성벽을 쌓고 백성을 모으세요\n" + th
			else:
				guide_label.text = th
		else:
			guide_label.text = ""
	if banner_label != null:
		if banner_override_timer > 0.0 and banner_override_text != "":
			banner_label.text = banner_override_text
		elif phase == Phase.DUSK_WARNING:
			banner_label.text = "곧 밤이 옵니다! 성벽과 활잡이를 점검하세요."
		elif phase == Phase.DAWN_SUMMARY:
			banner_label.text = last_dawn_summary
		elif str(general.get("bubble", "")) != "":
			banner_label.text = "[%s] %s" % [general["name"], general["bubble"]]
		elif phase == Phase.DAY and is_blood_moon_night(day):
			banner_label.text = "오늘 밤 붉은 달이 뜱니다 — 방어를 강화하세요!"
		elif phase == Phase.DAY and is_rest_day(day):
			banner_label.text = "휴식일 — 오늘 밤 도깨비가 줄어듭니다."
		elif morale_timer > 0.0:
			banner_label.text = "성황당 사기 충천! (남은 시간 %.0f초)" % morale_timer
		else:
			banner_label.text = ""
	if btn_action != null:
		var act := _get_context_action()
		btn_action.visible = str(act.get("id", "")) != ""
		btn_action.text = str(act.get("label", ""))
		btn_action.disabled = not bool(act.get("enabled", false))
	if btn_promote != null:
		btn_promote.disabled = count_units(Job.ARCHER) <= 0 or king_coins < int(balance.get_value("costs", "promote_officer", 4))
	if btn_squad != null:
		var any_portal := false
		for p in portals:
			if not p.get("destroyed", false):
				any_portal = true
		btn_squad.disabled = count_units(Job.OFFICER) <= 0 or not any_portal
	if btn_special != null:
		btn_special.disabled = mount_stamina < 20.0
		btn_special.text = "탈것 특수능력: %s" % str(balance.data.get("mounts", {}).get(current_mount, {}).get("special", "특수능력"))


# =========================================================
# Sprint 10: Title / Result overlays, New Game / Continue / Restart
# =========================================================
func _style_button(btn: Button, bg: Color = Color(0.22, 0.17, 0.10, 0.95), border: Color = Color(0.95, 0.78, 0.28)) -> void:
	btn.add_theme_font_override("font", KOREAN_FONT)
	btn.add_theme_font_size_override("font_size", 24)
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_width_left = 3
	sb.border_width_right = 3
	sb.border_width_top = 3
	sb.border_width_bottom = 3
	sb.border_color = border
	sb.corner_radius_top_left = 14
	sb.corner_radius_top_right = 14
	sb.corner_radius_bottom_left = 14
	sb.corner_radius_bottom_right = 14
	btn.add_theme_stylebox_override("normal", sb)
	var sb_hover := sb.duplicate()
	sb_hover.bg_color = bg.lightened(0.16)
	btn.add_theme_stylebox_override("hover", sb_hover)
	btn.add_theme_stylebox_override("pressed", sb_hover)
	var sb_dis := sb.duplicate()
	sb_dis.bg_color = Color(0.14, 0.14, 0.17, 0.75)
	sb_dis.border_color = Color(0.42, 0.42, 0.46)
	btn.add_theme_stylebox_override("disabled", sb_dis)
	btn.add_theme_color_override("font_color", Color(1.0, 0.94, 0.82))
	btn.add_theme_color_override("font_disabled_color", Color(0.56, 0.56, 0.60))


func _make_overlay() -> Dictionary:
	var ov := Control.new()
	ov.set_anchors_preset(Control.PRESET_FULL_RECT)
	ov.mouse_filter = Control.MOUSE_FILTER_STOP
	hud_layer.add_child(ov)
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.04, 0.05, 0.09, 0.74)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ov.add_child(dim)
	var vbox := VBoxContainer.new()
	vbox.anchor_left = 0.5
	vbox.anchor_right = 0.5
	vbox.anchor_top = 0.5
	vbox.anchor_bottom = 0.5
	vbox.offset_left = -330.0
	vbox.offset_right = 330.0
	vbox.offset_top = -240.0
	vbox.offset_bottom = 240.0
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 14)
	ov.add_child(vbox)
	return {"root": ov, "vbox": vbox}


func _make_label(text: String, font_size: int, color: Color, outline: bool = false) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	lbl.add_theme_font_override("font", KOREAN_FONT)
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", color)
	if outline:
		lbl.add_theme_color_override("font_outline_color", Color(0.05, 0.04, 0.04, 0.9))
		lbl.add_theme_constant_override("outline_size", 6)
	return lbl


func _setup_overlays() -> void:
	# ---------- Title overlay ----------
	var t := _make_overlay()
	title_overlay = t["root"]
	var tv: VBoxContainer = t["vbox"]
	tv.add_child(_make_label("킹덤오브조선", 56, Color(1.0, 0.92, 0.68), true))
	tv.add_child(_make_label("세자의 한양 지키기 — 낮에는 엽전을 모으고, 밤에는 귀문을 막아내세요", 20, Color(0.90, 0.92, 0.96)))
	tv.add_child(_make_label(" ", 10, Color(1, 1, 1)))
	btn_new_game = Button.new()
	btn_new_game.text = "새 게임 시작"
	btn_new_game.custom_minimum_size = Vector2(400, 64)
	btn_new_game.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_style_button(btn_new_game)
	btn_new_game.pressed.connect(start_new_game)
	tv.add_child(btn_new_game)
	btn_continue = Button.new()
	btn_continue.text = "이어하기"
	btn_continue.custom_minimum_size = Vector2(400, 64)
	btn_continue.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_style_button(btn_continue, Color(0.14, 0.24, 0.24, 0.95), Color(0.52, 0.86, 0.80))
	btn_continue.pressed.connect(continue_game)
	tv.add_child(btn_continue)
	hint_label = _make_label("화면을 터치하면 배경음이 재생됩니다", 16, Color(0.74, 0.80, 0.88))
	tv.add_child(hint_label)

	# ---------- Result overlay (victory / defeat) ----------
	var r := _make_overlay()
	result_overlay = r["root"]
	var rv: VBoxContainer = r["vbox"]
	result_title_label = _make_label("지역 클리어!", 52, Color(1.0, 0.88, 0.45), true)
	rv.add_child(result_title_label)
	result_stats_label = _make_label("", 20, Color(0.92, 0.94, 0.98))
	result_stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result_stats_label.custom_minimum_size = Vector2(600, 0)
	rv.add_child(result_stats_label)
	btn_next_region = Button.new()
	btn_next_region.text = "다음 지역으로 →"
	btn_next_region.custom_minimum_size = Vector2(400, 64)
	btn_next_region.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_style_button(btn_next_region, Color(0.14, 0.26, 0.22, 0.95), Color(0.62, 0.92, 0.68))
	btn_next_region.pressed.connect(start_next_region)
	rv.add_child(btn_next_region)
	btn_restart = Button.new()
	btn_restart.text = "다시 시작"
	btn_restart.custom_minimum_size = Vector2(400, 64)
	btn_restart.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_style_button(btn_restart)
	btn_restart.pressed.connect(restart_game)
	rv.add_child(btn_restart)
	result_overlay.visible = false
	title_overlay.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			unlock_audio()
	)
	result_overlay.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			unlock_audio()
	)


func _hide_overlays() -> void:
	if title_overlay != null:
		title_overlay.visible = false
	if result_overlay != null:
		result_overlay.visible = false


func _show_title_overlay() -> void:
	if title_overlay == null:
		return
	title_overlay.visible = true
	if result_overlay != null:
		result_overlay.visible = false
	if btn_continue != null:
		btn_continue.disabled = not has_save()


func _show_result_overlay(victory: bool) -> void:
	if result_overlay == null:
		return
	title_overlay.visible = false
	result_overlay.visible = true
	if victory:
		result_title_label.text = "지역 클리어!"
		result_title_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.45))
		var regions: Array = balance.data.get("regions", [])
		var has_next := region_idx + 1 < regions.size()
		result_stats_label.text = "%s 클리어 — %d일차 · 도깨비 처치 %d · 남은 엽전 %d · 본진 %d단계\n%s" % [
			str(_get_region().get("name", "지역")), day, total_dokkaebi_defeated, king_coins, get_town_tier(),
			"다음 지역에서 더 강한 도깨비가 기다립니다." if has_next else "모든 지역의 귀문을 봉인했습니다! 승리의 세자!"
		]
		if btn_next_region != null:
			btn_next_region.visible = has_next
			if has_next:
				btn_next_region.text = "다음 지역으로: %s →" % str(regions[region_idx + 1].get("name", ""))
	else:
		result_title_label.text = "패배"
		result_title_label.add_theme_color_override("font_color", Color(1.0, 0.46, 0.42))
		result_stats_label.text = "%s\n도달: %d일차 · 처치한 도깨비 %d · 남은 엽전 %d" % [game_over_reason, day, total_dokkaebi_defeated, king_coins]
		if btn_next_region != null:
			btn_next_region.visible = false


func start_new_game() -> void:
	unlock_audio()
	_init_world()
	game_started = true


func continue_game() -> void:
	unlock_audio()
	if load_game():
		game_started = true
	else:
		_init_world()
		game_started = true


func restart_game() -> void:
	unlock_audio()
	_init_world()
	game_started = true


func start_next_region() -> void:
	unlock_audio()
	var regions: Array = balance.data.get("regions", [])
	if region_idx + 1 < regions.size():
		_init_world(region_idx + 1)
	else:
		_init_world(region_idx)
	game_started = true
	add_banner("%s 입성! 더 강한 도깨비가 기다립니다." % str(_get_region().get("name", "")), 3.5)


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
	var cam_x: float = cam.position.x if cam != null else king_x
	var view_l := cam_x - 780.0
	var view_w := 1560.0
	var season_idx := get_season_index()
	var winter := is_winter()
	var region: Dictionary = _get_region()

	# ---------------- Palette (차분한 조선색) ----------------
	var sky_top := Color(0.36, 0.52, 0.66)
	var sky_bot := Color(0.72, 0.80, 0.84)
	var mtn_far := Color(0.44, 0.52, 0.58)
	var mtn_mid := Color(0.34, 0.44, 0.44)
	var mtn_near := Color(0.24, 0.35, 0.30)
	var grass_col := Color(0.34, 0.48, 0.28)
	var soil_col := Color(0.32, 0.24, 0.16)
	var deep_col := Color(0.20, 0.16, 0.12)
	var fog_col := Color(0.86, 0.90, 0.94, 0.10)
	match season_idx:
		1:
			sky_top = Color(0.26, 0.50, 0.70)
			sky_bot = Color(0.66, 0.82, 0.86)
			grass_col = Color(0.28, 0.48, 0.24)
		2:
			sky_top = Color(0.46, 0.44, 0.52)
			sky_bot = Color(0.86, 0.72, 0.54)
			mtn_far = Color(0.50, 0.42, 0.40)
			mtn_mid = Color(0.42, 0.32, 0.30)
			mtn_near = Color(0.30, 0.28, 0.20)
			grass_col = Color(0.46, 0.42, 0.24)
			soil_col = Color(0.34, 0.26, 0.18)
		3:
			sky_top = Color(0.56, 0.62, 0.70)
			sky_bot = Color(0.86, 0.88, 0.90)
			mtn_far = Color(0.60, 0.66, 0.74)
			mtn_mid = Color(0.52, 0.58, 0.64)
			mtn_near = Color(0.44, 0.50, 0.54)
			grass_col = Color(0.84, 0.88, 0.92)
			soil_col = Color(0.46, 0.44, 0.46)
			deep_col = Color(0.30, 0.30, 0.34)
	if phase == Phase.DAY and region.has("sky_day_top"):
		var rt: Array = region.get("sky_day_top", [])
		var rb: Array = region.get("sky_day_bot", [])
		var rf: Array = region.get("mtn_far", [])
		var rn: Array = region.get("mtn_near", [])
		if rt.size() >= 3 and rb.size() >= 3:
			sky_top = Color(float(rt[0]), float(rt[1]), float(rt[2]))
			sky_bot = Color(float(rb[0]), float(rb[1]), float(rb[2]))
		if rf.size() >= 3:
			mtn_far = Color(float(rf[0]), float(rf[1]), float(rf[2]))
			mtn_mid = mtn_far.lerp(sky_bot, 0.22)
		if rn.size() >= 3:
			mtn_near = Color(float(rn[0]), float(rn[1]), float(rn[2]))
	if phase == Phase.DUSK_WARNING:
		sky_top = Color(0.30, 0.20, 0.32)
		sky_bot = Color(0.86, 0.48, 0.28)
		mtn_far = Color(0.42, 0.25, 0.30)
		mtn_mid = Color(0.32, 0.20, 0.24)
		mtn_near = Color(0.24, 0.17, 0.18)
		grass_col = grass_col.darkened(0.28)
		soil_col = soil_col.darkened(0.25)
		deep_col = deep_col.darkened(0.20)
	elif phase == Phase.NIGHT:
		sky_top = Color(0.05, 0.07, 0.16)
		sky_bot = Color(0.14, 0.18, 0.32)
		mtn_far = Color(0.10, 0.13, 0.24)
		mtn_mid = Color(0.08, 0.11, 0.20)
		mtn_near = Color(0.07, 0.11, 0.13)
		grass_col = grass_col.darkened(0.62)
		soil_col = soil_col.darkened(0.55)
		deep_col = deep_col.darkened(0.50)
		fog_col = Color(0.35, 0.42, 0.62, 0.10)
	elif phase == Phase.DAWN_SUMMARY:
		sky_top = Color(0.30, 0.30, 0.48)
		sky_bot = Color(0.86, 0.66, 0.56)
		mtn_far = Color(0.34, 0.32, 0.44)
		mtn_mid = Color(0.28, 0.28, 0.36)
		mtn_near = Color(0.22, 0.26, 0.28)
		grass_col = grass_col.darkened(0.22)
		soil_col = soil_col.darkened(0.20)
		deep_col = deep_col.darkened(0.15)

	# ---------------- 1. Sky, celestial, clouds ----------------
	var bands := 8
	var band_top := -260.0
	var band_h := (ground_y + 260.0) / float(bands)
	for b in range(bands):
		var t := float(b) / float(bands - 1)
		draw_rect(Rect2(view_l, band_top + b * band_h, view_w, band_h + 2.0), sky_top.lerp(sky_bot, t))

	if phase == Phase.NIGHT:
		for i in range(34):
			var sx := cam_x - 760.0 + fmod(float((i * 211) % 1520), 1520.0)
			var sy := 26.0 + float((i * 97) % 240)
			var tw := 0.5 + 0.5 * sin(anim_time * 1.7 + float(i))
			draw_rect(Rect2(sx, sy, 2, 2), Color(0.90, 0.92, 1.0, 0.30 + 0.40 * tw))
		draw_circle(Vector2(cam_x - 220.0, 96.0), 300.0, Color(0.30, 0.36, 0.62, 0.05))

	for i in range(4):
		var cl_x := cam_x - 940.0 + fmod(float(i * 520) + anim_time * (3.0 + float(i)), 1900.0)
		var cl_y := 84.0 + float((i * 53) % 70)
		var cloud_col := Color(1.0, 1.0, 1.0, 0.18) if phase != Phase.NIGHT else Color(0.5, 0.56, 0.72, 0.14)
		if winter:
			cloud_col = Color(0.95, 0.96, 0.98, 0.30) if phase != Phase.NIGHT else cloud_col
		draw_rect(Rect2(cl_x, cl_y, 150, 14), cloud_col)
		draw_rect(Rect2(cl_x + 24, cl_y - 10, 92, 12), cloud_col)
		draw_rect(Rect2(cl_x + 52, cl_y - 20, 54, 12), cloud_col)

	var cel_x := cam_x + 230.0
	if phase == Phase.NIGHT:
		var moon_col := Color(0.96, 0.94, 0.78)
		if is_blood_moon_night():
			draw_circle(Vector2(cel_x, 118), 52, Color(0.90, 0.16, 0.12, 0.20))
			draw_circle(Vector2(cel_x, 118), 34, Color(0.90, 0.16, 0.12, 0.16))
			moon_col = Color(0.94, 0.30, 0.22)
		draw_circle(Vector2(cel_x, 118), 26, moon_col)
		draw_circle(Vector2(cel_x + 10, 112), 22, sky_top.lerp(sky_bot, 0.35))
	else:
		draw_circle(Vector2(cel_x, 130), 32, Color(1.0, 0.90, 0.52, 0.26))
		draw_circle(Vector2(cel_x, 130), 20, Color(1.0, 0.94, 0.68))

	# ---------------- 2. Parallax mountains, fog, silhouettes ----------------
	var f_far := 0.25
	var off_far := fmod(cam_x * f_far, 300.0)
	for i in range(-5, 6):
		var sx := cam_x + float(i) * 300.0 - off_far
		var idx := int(round((cam_x * f_far + float(i) * 300.0 - off_far) / 300.0))
		var h := 148.0 + float(abs(idx * 37) % 62)
		draw_colored_polygon(PackedVector2Array([
			Vector2(sx - 215.0, ground_y),
			Vector2(sx, ground_y - h),
			Vector2(sx + 215.0, ground_y),
		]), mtn_far)
		if winter:
			draw_colored_polygon(PackedVector2Array([
				Vector2(sx - 62.0, ground_y - h * 0.70),
				Vector2(sx, ground_y - h),
				Vector2(sx + 62.0, ground_y - h * 0.70),
				Vector2(sx + 24.0, ground_y - h * 0.76),
				Vector2(sx - 10.0, ground_y - h * 0.71),
			]), Color(0.94, 0.96, 0.98, 0.72))

	var f_mid := 0.45
	var off_mid := fmod(cam_x * f_mid, 240.0)
	for i in range(-5, 6):
		var sx := cam_x + float(i) * 240.0 - off_mid
		var idx := int(round((cam_x * f_mid + float(i) * 240.0 - off_mid) / 240.0))
		var h := 86.0 + float(abs(idx * 29) % 46)
		draw_colored_polygon(PackedVector2Array([
			Vector2(sx - 165.0, ground_y),
			Vector2(sx, ground_y - h),
			Vector2(sx + 165.0, ground_y),
		]), mtn_mid)

	# Fog ribbon between mid and near layers
	draw_rect(Rect2(view_l, ground_y - 100.0, view_w, 48.0), fog_col)
	draw_rect(Rect2(view_l, ground_y - 72.0, view_w, 28.0), Color(fog_col.r, fog_col.g, fog_col.b, fog_col.a * 0.7))

	var f_near := 0.68
	var off_near := fmod(cam_x * f_near, 170.0)
	for i in range(-6, 7):
		var sx := cam_x + float(i) * 170.0 - off_near
		var idx := int(round((cam_x * f_near + float(i) * 170.0 - off_near) / 170.0))
		var hh := 38.0 + float(abs(idx * 13) % 30)
		draw_colored_polygon(PackedVector2Array([
			Vector2(sx - 130.0, ground_y),
			Vector2(sx - 20.0, ground_y - hh),
			Vector2(sx + 122.0, ground_y),
		]), mtn_near)
		var tree_col: Color = mtn_near.darkened(0.28)
		if idx % 3 == 0:
			# pine silhouette
			var px := sx - 34.0
			draw_rect(Rect2(px - 2.0, ground_y - 24.0, 4.0, 24.0), tree_col)
			draw_colored_polygon(PackedVector2Array([Vector2(px - 14.0, ground_y - 20.0), Vector2(px, ground_y - 62.0), Vector2(px + 14.0, ground_y - 20.0)]), tree_col)
			draw_colored_polygon(PackedVector2Array([Vector2(px - 10.0, ground_y - 40.0), Vector2(px, ground_y - 74.0), Vector2(px + 10.0, ground_y - 40.0)]), tree_col)
		elif idx % 3 == 1:
			# bamboo cluster silhouette
			for b in range(3):
				var bx := sx + 26.0 + float(b) * 8.0
				var bh := 56.0 + float((b * 11 + abs(idx)) % 16)
				draw_rect(Rect2(bx, ground_y - bh, 3.0, bh), tree_col)
				draw_rect(Rect2(bx - 5.0, ground_y - bh + 12.0, 12.0, 3.0), tree_col)
				draw_rect(Rect2(bx - 4.0, ground_y - bh + 24.0, 11.0, 3.0), tree_col)

	# Ground strata
	draw_rect(Rect2(view_l, ground_y, view_w, 18.0), grass_col)
	draw_rect(Rect2(view_l, ground_y + 18.0, view_w, 32.0), soil_col)
	draw_rect(Rect2(view_l, ground_y + 50.0, view_w, 330.0), deep_col)
	if winter:
		draw_rect(Rect2(view_l, ground_y, view_w, 6.0), Color(0.96, 0.98, 1.0, 0.85))
	for i in range(-5, 6):
		var tx := cam_x - fmod(cam_x, 260.0) + float(i) * 260.0 + 60.0
		draw_rect(Rect2(tx, ground_y - 5.0, 3.0, 5.0), grass_col.darkened(0.22))
		draw_rect(Rect2(tx + 7.0, ground_y - 4.0, 3.0, 4.0), grass_col.darkened(0.22))

	# ---------------- 3. World entities ----------------
	# 3a. Portals (귀문)
	for p in portals:
		var px := float(p["x"])
		if p.get("destroyed", false):
			draw_rect(Rect2(px - 22.0, ground_y - 16.0, 44.0, 16.0), Color(0.30, 0.26, 0.30))
			_draw_nameplate(px, ground_y - 26.0, "귀문(파괴)", Color(0.75, 0.75, 0.75))
		else:
			var pulse := 0.72 + 0.08 * sin(anim_time * 3.0 + px)
			draw_circle(Vector2(px, ground_y - 60.0), 52.0, Color(0.56, 0.18, 0.68, 0.10))
			draw_rect(Rect2(px - 28.0, ground_y - 118.0, 12.0, 118.0), Color(0.30, 0.12, 0.34))
			draw_rect(Rect2(px + 16.0, ground_y - 118.0, 12.0, 118.0), Color(0.30, 0.12, 0.34))
			draw_rect(Rect2(px - 36.0, ground_y - 130.0, 72.0, 16.0), Color(0.20, 0.08, 0.24))
			draw_rect(Rect2(px - 16.0, ground_y - 110.0, 32.0, 110.0), Color(0.56, 0.18, 0.68, pulse))
			draw_rect(Rect2(px - 8.0, ground_y - 86.0, 16.0, 12.0), Color(0.80, 0.50, 0.94, 0.5))
			_draw_nameplate(px, ground_y - 140.0, "귀문", Color(0.95, 0.65, 1.0))
			# HP bar
			var hp_ratio := clampf(float(p["hp"]) / maxf(1.0, float(p["max_hp"])), 0.0, 1.0)
			draw_rect(Rect2(px - 30.0, ground_y - 152.0, 60.0, 4.0), Color(0.12, 0.06, 0.14))
			draw_rect(Rect2(px - 30.0, ground_y - 152.0, 60.0 * hp_ratio, 4.0), Color(0.80, 0.44, 0.96))

	# 3b. Town center (본진: 모닥불 -> 궁궐 문 -> 궁궐)
	_draw_town_center()

	# 3c. Hojo Treasury Vault Keeper (호조 금고지기)
	draw_rect(Rect2(vault_x - 14.0, ground_y - 36.0, 28.0, 36.0), Color(0.28, 0.34, 0.46))
	draw_rect(Rect2(vault_x - 18.0, ground_y - 44.0, 36.0, 10.0), Color(0.18, 0.22, 0.32))
	draw_rect(Rect2(vault_x - 4.0, ground_y - 28.0, 8.0, 8.0), Color(0.92, 0.78, 0.32))
	_draw_nameplate(vault_x, ground_y - 50.0, "호조 금고지기" if (vault_coins == 0 and vault_jades == 0) else "금고(엽%d·옥%d)" % [vault_coins, vault_jades], Color(0.84, 0.92, 1.0))

	# 3d. Hidden Old Tree (고목)
	var tree_x := float(hidden_tree["x"])
	var tree_canopy := Color(0.18, 0.58, 0.42) if hidden_tree.get("opened", false) else (Color(0.42, 0.36, 0.20) if season_idx == 2 else (Color(0.72, 0.76, 0.80) if winter else Color(0.24, 0.38, 0.22)))
	draw_rect(Rect2(tree_x - 16.0, ground_y - 96.0, 32.0, 96.0), Color(0.32, 0.22, 0.14))
	draw_rect(Rect2(tree_x - 44.0, ground_y - 134.0, 88.0, 44.0), tree_canopy)
	draw_rect(Rect2(tree_x - 28.0, ground_y - 156.0, 56.0, 26.0), tree_canopy.lightened(0.12))
	if not hidden_tree.get("opened", false):
		draw_circle(Vector2(tree_x - 24.0, ground_y - 120.0 + sin(anim_time * 3.0) * 6.0), 4.0, Color(0.65, 1.0, 0.65))
		draw_circle(Vector2(tree_x + 26.0, ground_y - 106.0 + cos(anim_time * 2.7) * 6.0), 4.0, Color(0.65, 1.0, 0.65))
	_draw_nameplate(tree_x, ground_y - 164.0, "고목(완료)" if hidden_tree.get("opened", false) else "고목(%d)" % int(hidden_tree["cost"]), Color(0.72, 1.0, 0.78))
	if not hidden_tree.get("opened", false):
		_draw_cost_pips(tree_x, ground_y - 194.0, int(hidden_tree["coins"]), int(hidden_tree["cost"]))

	# 3e. Shops (기와 가판대)
	for s in shops:
		var sx := float(s["x"])
		draw_rect(Rect2(sx - 24.0, ground_y - 44.0, 48.0, 44.0), Color(0.62, 0.48, 0.32))
		draw_rect(Rect2(sx - 24.0, ground_y - 44.0, 10.0, 44.0), Color(0.52, 0.40, 0.26))
		draw_rect(Rect2(sx - 28.0, ground_y - 52.0, 56.0, 10.0), Color(0.24, 0.26, 0.30))
		draw_rect(Rect2(sx - 20.0, ground_y - 60.0, 40.0, 10.0), Color(0.28, 0.30, 0.34))
		_draw_nameplate(sx, ground_y - 66.0, str(s["label"]), Color(1.0, 0.94, 0.76))
		_draw_cost_pips(sx, ground_y - 96.0, int(s["stock"]), int(s["cost"]))

	# 3f. Farmlands (논)
	for fp in farm_plots:
		var fx := float(fp["x"])
		var built := bool(fp.get("built", false))
		draw_rect(Rect2(fx - 34.0, ground_y - 8.0, 68.0, 8.0), Color(0.28, 0.48, 0.62) if built else Color(0.46, 0.38, 0.26))
		if built:
			for gx in range(-26, 28, 12):
				var crop_col := Color(0.48, 0.78, 0.28)
				if season_idx == 2:
					crop_col = Color(0.82, 0.62, 0.22)
				elif winter:
					crop_col = Color(0.72, 0.74, 0.78)
				draw_rect(Rect2(fx + gx, ground_y - 20.0, 4.0, 14.0), crop_col)
		_draw_nameplate(fx, ground_y - 26.0, "논(수확)" if built else "논(%d)" % int(balance.get_value("costs", "farm_plot", 3)), Color(0.76, 0.96, 0.56))
		if not built:
			_draw_cost_pips(fx, ground_y - 56.0, int(fp["coins"]), int(balance.get_value("costs", "farm_plot", 3)))

	# 3g. Walls (흙더미 -> 목책 -> 석벽 Lv.2/3) + torches
	for w in walls:
		var wx := float(w["x"])
		var tier := int(w["tier"])
		var torch_y := ground_y - 56.0
		if tier == 0:
			draw_colored_polygon(PackedVector2Array([
				Vector2(wx - 22.0, ground_y),
				Vector2(wx, ground_y - 20.0),
				Vector2(wx + 22.0, ground_y),
			]), Color(0.48, 0.38, 0.26))
			_draw_nameplate(wx, ground_y - 26.0, "흙더미(%d)" % int(balance.get_value("costs", "wall_tier_1", 1)), Color(0.92, 0.85, 0.70))
			_draw_cost_pips(wx, ground_y - 56.0, int(w["coins"]), _get_wall_upgrade_cost(1))
			continue
		if tier == 1:
			for px in [-12, -4, 4, 12]:
				draw_rect(Rect2(wx + float(px) - 3.0, ground_y - 52.0, 6.0, 52.0), Color(0.58, 0.40, 0.20))
			draw_rect(Rect2(wx - 20.0, ground_y - 34.0, 40.0, 5.0), Color(0.46, 0.32, 0.16))
			_draw_nameplate(wx, ground_y - 58.0, "목책", Color(1.0, 0.90, 0.70))
			torch_y = ground_y - 60.0
			var next_cost := _get_wall_upgrade_cost(2)
			if can_upgrade_wall_to(2):
				_draw_cost_pips(wx, ground_y - 88.0, int(w["coins"]), next_cost)
			else:
				_draw_nameplate(wx, ground_y - 80.0, "본진 2단계", Color(0.90, 0.62, 0.56))
		else:
			var h := 74.0 if tier == 2 else 98.0
			draw_rect(Rect2(wx - 18.0, ground_y - h, 36.0, h), Color(0.58, 0.60, 0.64))
			draw_rect(Rect2(wx - 18.0, ground_y - h, 10.0, h), Color(0.48, 0.50, 0.54))
			for cx in [-16, 0, 12]:
				draw_rect(Rect2(wx + float(cx), ground_y - h - 8.0, 8.0, 8.0), Color(0.72, 0.74, 0.78))
			# damage indicator cracks / hp bar
			var w_ratio := clampf(float(w["hp"]) / maxf(1.0, float(w["max_hp"])), 0.0, 1.0)
			if w_ratio < 0.999:
				draw_rect(Rect2(wx - 20.0, ground_y - h - 20.0, 40.0, 4.0), Color(0.12, 0.10, 0.10))
				draw_rect(Rect2(wx - 20.0, ground_y - h - 20.0, 40.0 * w_ratio, 4.0), Color(0.84, 0.72, 0.42) if w_ratio > 0.35 else Color(0.92, 0.38, 0.32))
			_draw_nameplate(wx, ground_y - h - 14.0, "석벽 Lv.%d" % tier, Color(0.90, 0.94, 1.0))
			torch_y = ground_y - h - 4.0
			if tier < 3:
				if can_upgrade_wall_to(tier + 1):
					_draw_cost_pips(wx, ground_y - h - 44.0, int(w["coins"]), _get_wall_upgrade_cost(tier + 1))
				else:
					_draw_nameplate(wx, ground_y - h - 36.0, "본진 2단계", Color(0.90, 0.62, 0.56))
		# torch glow on built walls (night / dusk)
		if phase == Phase.NIGHT or phase == Phase.DUSK_WARNING:
			var fl := sin(anim_time * 9.0 + wx * 0.05) * 2.0
			draw_circle(Vector2(wx + 20.0, torch_y), 28.0, Color(1.0, 0.58, 0.20, 0.12))
			draw_rect(Rect2(wx + 18.0, torch_y - 10.0 + fl * 0.4, 4.0, 10.0), Color(1.0, 0.60, 0.20))
			draw_rect(Rect2(wx + 19.0, torch_y - 6.0 + fl * 0.4, 2.0, 6.0), Color(1.0, 0.90, 0.40))

	# 3h. Watchtowers (망루 Lv.1 / Lv.2)
	for t in towers:
		var tx2 := float(t["x"])
		var ttier := int(t["tier"])
		if ttier == 0:
			draw_rect(Rect2(tx2 - 16.0, ground_y - 16.0, 32.0, 16.0), Color(0.48, 0.42, 0.34))
			_draw_nameplate(tx2, ground_y - 22.0, "망루 터(%d)" % int(balance.get_value("costs", "tower_tier_1", 3)), Color(0.86, 0.82, 0.74))
			_draw_cost_pips(tx2, ground_y - 52.0, int(t["coins"]), int(balance.get_value("costs", "tower_tier_1", 3)))
		else:
			var th := 96.0 if ttier == 1 else 112.0
			draw_rect(Rect2(tx2 - 14.0, ground_y - th, 8.0, th), Color(0.52, 0.36, 0.20))
			draw_rect(Rect2(tx2 + 6.0, ground_y - th, 8.0, th), Color(0.52, 0.36, 0.20))
			draw_rect(Rect2(tx2 - 22.0, ground_y - th - 8.0, 44.0, 12.0), Color(0.44, 0.30, 0.18))
			draw_rect(Rect2(tx2 - 26.0, ground_y - th - 26.0, 52.0, 10.0), Color(0.22, 0.24, 0.30))
			draw_rect(Rect2(tx2 - 16.0, ground_y - th - 16.0, 32.0, 8.0), Color(0.22, 0.24, 0.30))
			if ttier >= 2:
				draw_rect(Rect2(tx2 - 26.0, ground_y - th - 26.0, 52.0, 3.0), Color(0.72, 0.60, 0.36))
				draw_rect(Rect2(tx2 + 20.0, ground_y - th - 50.0, 3.0, 26.0), Color(0.34, 0.26, 0.16))
				draw_rect(Rect2(tx2 + 23.0, ground_y - th - 48.0, 14.0, 9.0), Color(0.62, 0.20, 0.20))
			if phase == Phase.NIGHT:
				draw_circle(Vector2(tx2, ground_y - th - 20.0), 24.0, Color(1.0, 0.66, 0.30, 0.10))
			_draw_nameplate(tx2, ground_y - th - 34.0, "망루" if ttier == 1 else "망루 Lv.2", Color(0.94, 0.94, 0.98))
			if ttier < 2:
				if can_upgrade_tower_to(2):
					_draw_cost_pips(tx2, ground_y - th - 64.0, int(t["coins"]), int(balance.get_value("costs", "tower_tier_2", 4)))
				else:
					_draw_nameplate(tx2, ground_y - th - 56.0, "본진 2단계", Color(0.90, 0.62, 0.56))

	# 3i. Fire carts (화차 / 신기전)
	_draw_fire_carts()

	# 3j. Wildlife (토끼 / 사슴)
	for wl in wildlife:
		var wx := float(wl["x"])
		if str(wl["kind"]) == "deer":
			draw_rect(Rect2(wx - 12.0, ground_y - 22.0, 24.0, 14.0), Color(0.72, 0.50, 0.28))
			draw_rect(Rect2(wx - 10.0, ground_y - 10.0, 4.0, 10.0), Color(0.52, 0.34, 0.18))
			draw_rect(Rect2(wx + 6.0, ground_y - 10.0, 4.0, 10.0), Color(0.52, 0.34, 0.18))
			draw_rect(Rect2(wx + 8.0, ground_y - 30.0, 8.0, 10.0), Color(0.76, 0.54, 0.32))
			draw_rect(Rect2(wx + 12.0, ground_y - 38.0, 3.0, 8.0), Color(0.42, 0.28, 0.16))
			_draw_nameplate(wx, ground_y - 42.0, "사슴", Color(1.0, 0.88, 0.70))
		else:
			draw_rect(Rect2(wx - 7.0, ground_y - 10.0, 14.0, 10.0), Color(0.94, 0.94, 0.94))
			draw_rect(Rect2(wx - 4.0, ground_y - 18.0, 3.0, 8.0), Color(0.96, 0.88, 0.90))
			draw_rect(Rect2(wx + 1.0, ground_y - 18.0, 3.0, 8.0), Color(0.96, 0.88, 0.90))

	# 3k. Peddler (보부상 + 황금 봇짐)
	var ped_x := float(peddler["x"])
	draw_rect(Rect2(ped_x - 10.0, ground_y - 36.0, 20.0, 28.0), Color(0.56, 0.32, 0.62))
	draw_rect(Rect2(ped_x - 6.0, ground_y - 46.0, 12.0, 10.0), Color(0.96, 0.82, 0.68))
	draw_rect(Rect2(ped_x - 12.0, ground_y - 52.0, 24.0, 6.0), Color(0.18, 0.18, 0.22))
	draw_rect(Rect2(ped_x + 8.0, ground_y - 34.0, 16.0, 18.0), Color(0.96, 0.78, 0.24))
	_draw_nameplate(ped_x, ground_y - 56.0, "보부상(%d)" % int(peddler["cost"]), Color(1.0, 0.82, 1.0))

	# 3l. Shrine (오래된 성황당, Sprint 12)
	_draw_hidden_shrine()
	# 3m. Dice board (저잣거리 주사위, Sprint 12)
	_draw_dice_board()

	# 3n. Units with distinct pixel silhouettes + nameplates
	for u in units:
		var ux := float(u["x"])
		var job := int(u["job"])
		match job:
			Job.VAGRANT:
				draw_rect(Rect2(ux - 7.0, ground_y - 26.0, 14.0, 26.0), Color(0.54, 0.54, 0.56))
				draw_rect(Rect2(ux - 5.0, ground_y - 34.0, 10.0, 8.0), Color(0.92, 0.78, 0.64))
				_draw_nameplate(ux, ground_y - 40.0, "방랑자(1)", Color(0.86, 0.86, 0.88))
			Job.PEASANT:
				draw_rect(Rect2(ux - 7.0, ground_y - 28.0, 14.0, 28.0), Color(0.88, 0.84, 0.74))
				draw_rect(Rect2(ux - 5.0, ground_y - 36.0, 10.0, 8.0), Color(0.94, 0.80, 0.66))
				_draw_nameplate(ux, ground_y - 42.0, "백성", Color(0.98, 0.96, 0.88))
			Job.ARCHER:
				draw_rect(Rect2(ux - 8.0, ground_y - 30.0, 16.0, 30.0), Color(0.22, 0.62, 0.34))
				draw_rect(Rect2(ux - 5.0, ground_y - 38.0, 10.0, 8.0), Color(0.94, 0.80, 0.66))
				draw_rect(Rect2(ux - 10.0, ground_y - 42.0, 20.0, 4.0), Color(0.20, 0.22, 0.20))
				draw_rect(Rect2(ux + 8.0, ground_y - 32.0, 3.0, 20.0), Color(0.58, 0.38, 0.18))
				_draw_nameplate(ux, ground_y - 48.0, "활잡이", Color(0.68, 1.0, 0.74))
			Job.BUILDER:
				draw_rect(Rect2(ux - 8.0, ground_y - 30.0, 16.0, 30.0), Color(0.24, 0.48, 0.84))
				draw_rect(Rect2(ux - 5.0, ground_y - 38.0, 10.0, 8.0), Color(0.94, 0.80, 0.66))
				draw_rect(Rect2(ux + 8.0, ground_y - 34.0, 8.0, 6.0), Color(0.72, 0.74, 0.78))
				_draw_nameplate(ux, ground_y - 44.0, "목수", Color(0.70, 0.86, 1.0))
			Job.FARMER:
				draw_rect(Rect2(ux - 8.0, ground_y - 30.0, 16.0, 30.0), Color(0.86, 0.70, 0.20))
				draw_rect(Rect2(ux - 12.0, ground_y - 42.0, 24.0, 6.0), Color(0.88, 0.78, 0.38))
				_draw_nameplate(ux, ground_y - 48.0, "농민", Color(1.0, 0.92, 0.56))
			Job.OFFICER:
				draw_rect(Rect2(ux - 10.0, ground_y - 36.0, 20.0, 36.0), Color(0.66, 0.18, 0.20))
				draw_rect(Rect2(ux - 7.0, ground_y - 48.0, 14.0, 10.0), Color(0.20, 0.20, 0.24))
				draw_rect(Rect2(ux + 10.0, ground_y - 52.0, 3.0, 44.0), Color(0.88, 0.86, 0.76))
				_draw_nameplate(ux, ground_y - 54.0, "무관", Color(1.0, 0.72, 0.72))

	# 3o. Fire Master (화포장) - Sprint 12
	_draw_fire_master()

	# 3p. Dokkaebi (variants: normal / swift / brute)
	for e in dokkaebis:
		_draw_dokkaebi(e)

	# 3q. Dropped Yeopjeon
	for c in dropped_coins:
		_draw_yeopjeon(Vector2(float(c["x"]), ground_y - 8.0), 8.0)

	for fx2 in drop_fx_list:
		var age2 := float(fx2["age"])
		var fy := ground_y - 60.0 + age2 * 82.0
		_draw_yeopjeon(Vector2(float(fx2["x"]), minf(ground_y - 10.0, fy)), 9.0)

	if royal_seal_dropped:
		draw_circle(Vector2(royal_seal_x, ground_y - 12.0), 22.0, Color(1.0, 0.90, 0.30, 0.16))
		draw_rect(Rect2(royal_seal_x - 10.0, ground_y - 20.0, 20.0, 20.0), Color(0.98, 0.88, 0.20))
		draw_rect(Rect2(royal_seal_x - 4.0, ground_y - 14.0, 8.0, 8.0), Color(0.80, 0.28, 0.22))
		_draw_nameplate(royal_seal_x, ground_y - 26.0, "어보!", Color(1.0, 0.96, 0.45))

	# 3r. General AI (궁장: teal armor + feathered helmet)
	var gx := float(general["x"])
	draw_rect(Rect2(gx - 11.0, ground_y - 44.0, 22.0, 44.0), Color(0.16, 0.54, 0.62))
	draw_rect(Rect2(gx - 11.0, ground_y - 44.0, 7.0, 44.0), Color(0.11, 0.40, 0.48))
	draw_rect(Rect2(gx - 7.0, ground_y - 54.0, 14.0, 10.0), Color(0.96, 0.82, 0.68))
	draw_rect(Rect2(gx - 10.0, ground_y - 62.0, 20.0, 8.0), Color(0.14, 0.28, 0.36))
	draw_rect(Rect2(gx - 2.0, ground_y - 72.0, 4.0, 10.0), Color(0.95, 0.32, 0.26))
	draw_rect(Rect2(gx + 11.0, ground_y - 54.0, 3.0, 44.0), Color(0.88, 0.80, 0.60))
	_draw_nameplate(gx, ground_y - 78.0, str(general["name"]), Color(0.60, 0.96, 1.0))

	# 3s. Battle fx (arrows, cannon shells)
	for fx in battle_fx:
		var f_age := float(fx["age"])
		var f_prog := clampf(f_age / float(fx["life"]), 0.0, 1.0)
		if str(fx["kind"]) == "arrow":
			var ax := lerpf(float(fx["x1"]), float(fx["x2"]), f_prog)
			var ay := ground_y - 48.0 - sin(f_prog * PI) * 28.0
			draw_line(Vector2(ax - 9.0, ay + 3.0), Vector2(ax, ay), Color(0.95, 0.88, 0.66), 2.0)
		elif str(fx["kind"]) == "cannon":
			var t_flight := minf(1.0, f_prog * 1.6)
			var bx := lerpf(float(fx["x1"]), float(fx["x2"]), t_flight)
			var by := ground_y - 44.0 - sin(t_flight * PI) * 90.0
			if f_prog < 0.62:
				draw_circle(Vector2(bx, by), 6.0, Color(0.22, 0.22, 0.26))
				draw_circle(Vector2(bx - 5.0, by + 2.0), 4.0, Color(1.0, 0.62, 0.20, 0.80))
				draw_circle(Vector2(bx - 10.0, by + 4.0), 3.0, Color(1.0, 0.86, 0.40, 0.55))
			else:
				var ep := (f_prog - 0.62) / 0.38
				var rr := 16.0 + ep * 48.0
				draw_arc(Vector2(float(fx["x2"]), ground_y - 18.0), rr, 0.0, TAU, 20, Color(1.0, 0.60, 0.20, 1.0 - ep), 4.0)
				draw_circle(Vector2(float(fx["x2"]), ground_y - 18.0), maxf(0.0, 14.0 * (1.0 - ep)), Color(1.0, 0.86, 0.36, 1.0 - ep))

	# 3t. Crown Prince on mount (세자, 기마 자세)
	_draw_crown_prince_and_mount()

	# 3u. Particles (coin/build/hit/fire/spark)
	for p in particles:
		var a := clampf(float(p["life"]) / float(p["max_life"]), 0.0, 1.0)
		var pcol: Color = p["color"]
		var psize := float(p["size"])
		draw_rect(Rect2(float(p["x"]) - psize * 0.5, float(p["y"]) - psize * 0.5, psize, psize), Color(pcol.r, pcol.g, pcol.b, a))

	# 3v. Weather: snow / petals / autumn leaves
	if winter:
		for i in range(54):
			var seed_x := float((i * 173 + 31) % 1500)
			var spd := 26.0 + float((i * 37) % 22)
			var sy := fmod(float((i * 97) % 420) + anim_time * spd, 420.0) + 40.0
			var drift := sin(anim_time * 1.2 + float(i)) * 14.0
			var sx := cam_x - 760.0 + fmod(seed_x + drift + float(i % 3) * 3.0, 1520.0)
			draw_rect(Rect2(sx, sy, 3.0, 3.0), Color(0.96, 0.98, 1.0, 0.80))
			draw_rect(Rect2(sx + 5.0, sy + 9.0, 2.0, 2.0), Color(0.90, 0.94, 1.0, 0.55))
	elif season_idx == 0:
		for i in range(18):
			var sy := fmod(float((i * 83) % 360) + anim_time * 18.0, 360.0) + 80.0
			var sx := cam_x - 740.0 + fmod(float((i * 211) % 1480) + sin(anim_time + float(i)) * 20.0, 1480.0)
			draw_rect(Rect2(sx, sy, 3.0, 3.0), Color(1.0, 0.86, 0.90, 0.65))
	elif season_idx == 2:
		for i in range(16):
			var sy := fmod(float((i * 67) % 340) + anim_time * 26.0, 340.0) + 100.0
			var sx := cam_x - 740.0 + fmod(float((i * 191) % 1480) - anim_time * 12.0 + 2000.0, 1480.0)
			draw_rect(Rect2(sx, sy, 4.0, 3.0), Color(0.86, 0.52, 0.20, 0.70))

	# 3w. Tap-to-move ripple & directional arrow indicator
	if ripple_timer > 0.0:
		var prog := 1.0 - (ripple_timer / 0.55)
		var r := 16.0 + prog * 34.0
		var alpha := clampf(1.0 - prog, 0.0, 1.0)
		draw_arc(ripple_world_pos, r, 0.0, TAU, 24, Color(1.0, 0.94, 0.58, alpha), 3.0)
		var arrow_txt := "◀" if ripple_dir < 0.0 else "▶"
		draw_string(KOREAN_FONT, ripple_world_pos + Vector2(-10.0, 8.0), arrow_txt, HORIZONTAL_ALIGNMENT_CENTER, 20, 26, Color(1.0, 0.96, 0.65, alpha))


func _draw_town_center() -> void:
	var tx := float(town_center["x"])
	var gy := ground_y
	var tier := get_town_tier()
	var flicker := sin(anim_time * 10.0) * 3.0
	var glow_alpha := 0.10 + 0.02 * sin(anim_time * 7.0)
	if phase == Phase.NIGHT:
		glow_alpha = 0.22 + 0.04 * sin(anim_time * 7.0)
	elif phase == Phase.DUSK_WARNING:
		glow_alpha = 0.16 + 0.03 * sin(anim_time * 7.0)
	draw_circle(Vector2(tx, gy - 26.0), 100.0 + flicker, Color(1.0, 0.58, 0.20, glow_alpha * 0.45))
	draw_circle(Vector2(tx, gy - 26.0), 60.0 + flicker * 0.5, Color(1.0, 0.64, 0.24, glow_alpha))
	if tier >= 2:
		# stone base
		draw_rect(Rect2(tx - 60.0, gy - 14.0, 120.0, 14.0), Color(0.42, 0.42, 0.46))
		draw_rect(Rect2(tx - 60.0, gy - 14.0, 120.0, 3.0), Color(0.56, 0.56, 0.60))
		# pillars + wall panels
		for px in [-46.0, -18.0, 18.0, 46.0]:
			draw_rect(Rect2(tx + px - 4.0, gy - 82.0, 8.0, 68.0), Color(0.50, 0.20, 0.18))
		draw_rect(Rect2(tx - 44.0, gy - 78.0, 34.0, 64.0), Color(0.22, 0.24, 0.28))
		draw_rect(Rect2(tx + 10.0, gy - 78.0, 34.0, 64.0), Color(0.22, 0.24, 0.28))
		# lit windows
		var win_col := Color(1.0, 0.80, 0.42) if (phase == Phase.NIGHT or phase == Phase.DAWN_SUMMARY) else Color(0.80, 0.68, 0.48)
		draw_rect(Rect2(tx - 35.0, gy - 66.0, 14.0, 16.0), win_col)
		draw_rect(Rect2(tx + 21.0, gy - 66.0, 14.0, 16.0), win_col)
		# gate door
		draw_rect(Rect2(tx - 8.0, gy - 44.0, 16.0, 30.0), Color(0.34, 0.18, 0.14))
		# tiled roof
		draw_rect(Rect2(tx - 72.0, gy - 96.0, 144.0, 14.0), Color(0.20, 0.24, 0.34))
		draw_rect(Rect2(tx - 60.0, gy - 106.0, 120.0, 12.0), Color(0.24, 0.28, 0.38))
		draw_rect(Rect2(tx - 42.0, gy - 114.0, 84.0, 10.0), Color(0.28, 0.32, 0.42))
		draw_rect(Rect2(tx - 78.0, gy - 100.0, 10.0, 6.0), Color(0.20, 0.24, 0.34))
		draw_rect(Rect2(tx + 68.0, gy - 100.0, 10.0, 6.0), Color(0.20, 0.24, 0.34))
		if tier >= 3:
			# second storey
			draw_rect(Rect2(tx - 46.0, gy - 140.0, 92.0, 28.0), Color(0.44, 0.20, 0.18))
			draw_rect(Rect2(tx - 32.0, gy - 134.0, 16.0, 14.0), win_col)
			draw_rect(Rect2(tx + 16.0, gy - 134.0, 16.0, 14.0), win_col)
			draw_rect(Rect2(tx - 62.0, gy - 154.0, 124.0, 14.0), Color(0.20, 0.24, 0.34))
			draw_rect(Rect2(tx - 46.0, gy - 166.0, 92.0, 13.0), Color(0.24, 0.28, 0.38))
			draw_rect(Rect2(tx - 30.0, gy - 176.0, 60.0, 11.0), Color(0.28, 0.32, 0.42))
			draw_rect(Rect2(tx - 68.0, gy - 158.0, 10.0, 6.0), Color(0.20, 0.24, 0.34))
			draw_rect(Rect2(tx + 58.0, gy - 158.0, 10.0, 6.0), Color(0.20, 0.24, 0.34))
		# banner flag
		draw_rect(Rect2(tx + 60.0, gy - 96.0, 3.0, 60.0), Color(0.34, 0.26, 0.16))
		draw_rect(Rect2(tx + 63.0, gy - 94.0 + sin(anim_time * 4.0) * 1.5, 16.0, 10.0), Color(0.58, 0.20, 0.20))
	else:
		# campfire base
		draw_rect(Rect2(tx - 24.0, gy - 10.0, 48.0, 10.0), Color(0.42, 0.26, 0.14))
		draw_colored_polygon(PackedVector2Array([
			Vector2(tx - 14.0, gy - 10.0),
			Vector2(tx, gy - 44.0 - flicker),
			Vector2(tx + 14.0, gy - 10.0),
		]), Color(0.96, 0.45, 0.12))
		draw_colored_polygon(PackedVector2Array([
			Vector2(tx - 7.0, gy - 10.0),
			Vector2(tx, gy - 28.0 - flicker * 0.5),
			Vector2(tx + 7.0, gy - 10.0),
		]), Color(1.0, 0.88, 0.28))
		for sp in range(3):
			var sp_age := fmod(anim_time * 0.9 + float(sp) * 0.33, 1.0)
			draw_rect(Rect2(tx - 6.0 + float(sp) * 6.0 + sin(anim_time * 3.0 + float(sp)) * 4.0, gy - 40.0 - sp_age * 36.0, 2.0, 2.0), Color(1.0, 0.72, 0.30, 1.0 - sp_age))
	var label := "%s Lv.%d" % [_town_label(tier), tier]
	var top_y := gy - 190.0 if tier >= 3 else (gy - 126.0 if tier >= 2 else gy - 112.0)
	_draw_nameplate(tx, top_y, label, Color(1.0, 0.90, 0.68))
	if can_upgrade_town():
		_draw_cost_pips(tx, top_y - 30.0, int(town_center["coins"]), get_town_upgrade_cost(tier + 1))


func _draw_fire_carts() -> void:
	var gy := ground_y
	var tiers: Array = balance.get_value("fire_cart", "tiers", [])
	for fc in fire_carts:
		var fx := float(fc["x"])
		var tier := int(fc["tier"])
		var lbl := str(tiers[clampi(tier, 0, tiers.size() - 1)].get("label", "화차"))
		if tier == 0:
			draw_rect(Rect2(fx - 22.0, gy - 8.0, 44.0, 8.0), Color(0.42, 0.34, 0.24))
			draw_rect(Rect2(fx - 16.0, gy - 16.0, 32.0, 8.0), Color(0.50, 0.40, 0.28))
			_draw_nameplate(fx, gy - 22.0, "%s(%d)" % [lbl, get_fire_cart_cost(1)], Color(0.92, 0.88, 0.76))
			if is_fire_cart_unlocked(1):
				_draw_cost_pips(fx, gy - 52.0, int(fc["coins"]), get_fire_cart_cost(1))
			else:
				_draw_nameplate(fx, gy - 44.0, "본진 2단계", Color(0.90, 0.62, 0.56))
		else:
			# cart base + wheels
			draw_rect(Rect2(fx - 24.0, gy - 26.0, 48.0, 16.0), Color(0.40, 0.28, 0.16))
			draw_rect(Rect2(fx - 24.0, gy - 26.0, 48.0, 4.0), Color(0.50, 0.36, 0.20))
			draw_circle(Vector2(fx - 14.0, gy - 9.0), 9.0, Color(0.26, 0.18, 0.12))
			draw_circle(Vector2(fx - 14.0, gy - 9.0), 3.5, Color(0.62, 0.50, 0.32))
			draw_circle(Vector2(fx + 14.0, gy - 9.0), 9.0, Color(0.26, 0.18, 0.12))
			draw_circle(Vector2(fx + 14.0, gy - 9.0), 3.5, Color(0.62, 0.50, 0.32))
			var aim := -1.0 if fx < 0.0 else 1.0
			if tier == 1:
				draw_rect(Rect2(fx - 4.0, gy - 38.0, 26.0, 12.0), Color(0.24, 0.26, 0.30))
				draw_rect(Rect2(fx + 16.0, gy - 36.0, 12.0, 8.0), Color(0.16, 0.18, 0.22))
				draw_rect(Rect2(fx - 12.0, gy - 32.0, 12.0, 8.0), Color(0.50, 0.34, 0.18))
				if phase == Phase.NIGHT:
					draw_circle(Vector2(fx + aim * 30.0, gy - 32.0), 8.0, Color(1.0, 0.62, 0.20, 0.30))
			else:
				# hwacha rocket rack
				draw_rect(Rect2(fx - 18.0, gy - 46.0, 36.0, 20.0), Color(0.32, 0.24, 0.40))
				for r in range(4):
					draw_rect(Rect2(fx - 15.0 + float(r) * 8.0, gy - 52.0, 5.0, 12.0), Color(0.86, 0.72, 0.36))
					draw_rect(Rect2(fx - 15.0 + float(r) * 8.0, gy - 56.0, 5.0, 4.0), Color(0.90, 0.28, 0.20))
			_draw_nameplate(fx, gy - 66.0, lbl, Color(1.0, 0.82, 0.62) if tier == 2 else Color(1.0, 0.88, 0.72))
			var next_ft := tier + 1
			if next_ft < tiers.size():
				if is_fire_cart_unlocked(next_ft):
					_draw_cost_pips(fx, gy - 96.0, int(fc["coins"]), get_fire_cart_cost(next_ft))
				else:
					_draw_nameplate(fx, gy - 88.0, "본진 3단계", Color(0.90, 0.62, 0.56))


func _draw_dokkaebi(e: Dictionary) -> void:
	var ex := float(e["x"])
	var gy := ground_y
	var variant := str(e.get("variant", "normal"))
	var tint := Color(0.80, 0.20, 0.24)
	var w := 24.0
	var h := 40.0
	var label := "도깨비"
	if variant == "swift":
		tint = Color(0.46, 0.32, 0.62)
		w = 16.0
		h = 28.0
		label = "잡귀"
	elif variant == "brute":
		tint = Color(0.52, 0.10, 0.14)
		w = 40.0
		h = 60.0
		label = "거대 도깨비"
	elif bool(e.get("from_peddler", false)):
		label = "도깨비(꽝)"
	var stride := sin(anim_time * (10.0 if variant == "swift" else 6.0) + ex * 0.1) * (3.0 if variant != "brute" else 1.5)
	draw_rect(Rect2(ex - w * 0.5, gy - h, w, h), tint)
	draw_rect(Rect2(ex - w * 0.5, gy - h, w * 0.28, h), tint.darkened(0.24))
	draw_rect(Rect2(ex - w * 0.5 + stride, gy - 6.0, w * 0.30, 6.0), tint.darkened(0.34))
	draw_rect(Rect2(ex + w * 0.5 - w * 0.30 + stride, gy - 6.0, w * 0.30, 6.0), tint.darkened(0.34))
	# horns
	var horn_w := maxf(4.0, w * 0.22)
	draw_rect(Rect2(ex - w * 0.42, gy - h - horn_w * 2.0, horn_w, horn_w * 2.0), Color(0.96, 0.92, 0.80))
	draw_rect(Rect2(ex + w * 0.42 - horn_w, gy - h - horn_w * 2.0, horn_w, horn_w * 2.0), Color(0.96, 0.92, 0.80))
	# eyes
	var eye_y := gy - h + maxf(6.0, h * 0.20)
	draw_rect(Rect2(ex - w * 0.26, eye_y, 4.0, 4.0), Color(1.0, 0.95, 0.35))
	draw_rect(Rect2(ex + w * 0.08, eye_y, 4.0, 4.0), Color(1.0, 0.95, 0.35))
	# club
	var club_w := maxf(6.0, w * 0.30)
	draw_rect(Rect2(ex + w * 0.5, gy - h * 0.80, club_w, h * 0.55), Color(0.32, 0.24, 0.20))
	# health bar for brute
	if variant == "brute":
		var ratio := clampf(float(e["hp"]) / maxf(1.0, float(e["max_hp"])), 0.0, 1.0)
		draw_rect(Rect2(ex - w * 0.5, gy - h - horn_w * 2.0 - 6.0, w, 3.0), Color(0.20, 0.06, 0.08))
		draw_rect(Rect2(ex - w * 0.5, gy - h - horn_w * 2.0 - 6.0, w * ratio, 3.0), Color(0.96, 0.34, 0.30))
	_draw_nameplate(ex, gy - h - horn_w * 2.0 - 10.0, label, Color(0.82, 0.68, 1.0) if variant == "swift" else Color(1.0, 0.58, 0.58))


func _draw_crown_prince_and_mount() -> void:
	var kx := king_x
	var gy := ground_y
	var facing := 1.0 if king_facing >= 0.0 else -1.0
	var moving := king_moving
	var gallop := sin(ride_cycle)
	var bob := (absf(gallop) * 2.2) if moving else sin(anim_time * 2.2) * 0.8
	var saddle_y := gy - 30.0

	# ---------------- Mount ----------------
	if current_mount == "cheongryong":
		var body_col := Color(0.14, 0.44, 0.62)
		var dark := Color(0.08, 0.28, 0.44)
		var light := Color(0.30, 0.66, 0.82)
		draw_colored_polygon(PackedVector2Array([
			Vector2(kx - facing * 24.0, gy - 26.0),
			Vector2(kx - facing * 50.0, gy - 36.0 - gallop * 4.0),
			Vector2(kx - facing * 24.0, gy - 16.0),
		]), dark)
		draw_rect(Rect2(kx - 26.0, gy - 28.0, 52.0, 16.0), body_col)
		draw_rect(Rect2(kx - 22.0, gy - 30.0, 44.0, 5.0), light)
		var leg_a := gallop * 5.0 if moving else 0.0
		draw_rect(Rect2(kx - 18.0 + leg_a, gy - 12.0, 5.0, 12.0), dark)
		draw_rect(Rect2(kx + 12.0 - leg_a, gy - 12.0, 5.0, 12.0), dark)
		draw_rect(Rect2(kx + facing * 20.0 - 5.0, gy - 44.0, 10.0, 18.0), body_col)
		draw_rect(Rect2(kx + facing * 26.0 - 6.0, gy - 52.0, 14.0, 10.0), body_col)
		draw_rect(Rect2(kx + facing * 26.0 - 6.0, gy - 52.0, 14.0, 3.0), light)
		draw_rect(Rect2(kx + facing * 24.0 - 2.0, gy - 62.0, 3.0, 10.0), Color(0.95, 0.88, 0.56))
		draw_rect(Rect2(kx + facing * 31.0 - 2.0, gy - 60.0, 3.0, 9.0), Color(0.95, 0.88, 0.56))
		draw_rect(Rect2(kx + facing * 32.0 - 2.0, gy - 48.0, 3.0, 3.0), Color(1.0, 0.90, 0.40))
		draw_rect(Rect2(kx + facing * 18.0 - 3.0, gy - 48.0, 4.0, 14.0), Color(0.78, 0.30, 0.24))
		draw_rect(Rect2(kx + facing * 36.0 - 2.0, gy - 46.0, 8.0, 2.0), Color(0.86, 0.92, 0.96))
		draw_rect(Rect2(kx - 14.0, saddle_y, 28.0, 6.0), Color(0.58, 0.18, 0.20))
		draw_rect(Rect2(kx - 14.0, saddle_y, 28.0, 2.0), Color(0.92, 0.76, 0.32))
	elif current_mount == "haetae":
		var body_col := Color(0.22, 0.62, 0.62)
		var dark := Color(0.14, 0.42, 0.46)
		var leg := gallop * 4.0 if moving else 0.0
		draw_rect(Rect2(kx - facing * 30.0 - 2.0, gy - 30.0, 5.0, 12.0), dark)
		draw_rect(Rect2(kx - 24.0, gy - 26.0, 48.0, 16.0), body_col)
		draw_rect(Rect2(kx - 24.0, gy - 26.0, 48.0, 4.0), Color(0.34, 0.74, 0.72))
		draw_rect(Rect2(kx - 20.0 + leg, gy - 10.0, 6.0, 10.0), dark)
		draw_rect(Rect2(kx + 14.0 - leg, gy - 10.0, 6.0, 10.0), dark)
		draw_rect(Rect2(kx + facing * 16.0 - 5.0, gy - 40.0, 10.0, 16.0), body_col)
		draw_rect(Rect2(kx + facing * 22.0 - 5.0, gy - 46.0, 12.0, 10.0), body_col)
		draw_rect(Rect2(kx + facing * 24.0 - 2.0, gy - 56.0, 4.0, 10.0), Color(0.96, 0.82, 0.32))
		draw_rect(Rect2(kx + facing * 12.0 - 2.0, gy - 42.0, 4.0, 12.0), Color(0.90, 0.46, 0.24))
		draw_rect(Rect2(kx + facing * 27.0 - 2.0, gy - 43.0, 3.0, 3.0), Color(1.0, 0.92, 0.42))
		draw_rect(Rect2(kx - 14.0, saddle_y, 28.0, 6.0), Color(0.58, 0.18, 0.20))
		draw_rect(Rect2(kx - 14.0, saddle_y, 28.0, 2.0), Color(0.92, 0.76, 0.32))
	else:
		var body_col := Color(0.48, 0.32, 0.20)
		var dark := Color(0.32, 0.21, 0.13)
		var leg := gallop * 5.0 if moving else 0.0
		draw_rect(Rect2(kx - facing * 30.0 - 3.0, gy - 32.0, 6.0, 14.0), dark)
		draw_rect(Rect2(kx - 24.0, gy - 26.0, 48.0, 15.0), body_col)
		draw_rect(Rect2(kx - 24.0, gy - 26.0, 48.0, 4.0), Color(0.60, 0.42, 0.27))
		draw_rect(Rect2(kx - 20.0, gy - 12.0, 5.0, 12.0), dark)
		draw_rect(Rect2(kx - 12.0 + leg, gy - 12.0, 5.0, 12.0), dark)
		draw_rect(Rect2(kx + 12.0 - leg, gy - 12.0, 5.0, 12.0), dark)
		draw_rect(Rect2(kx + 16.0, gy - 12.0, 5.0, 12.0), dark)
		draw_rect(Rect2(kx + facing * 17.0 - 5.0, gy - 42.0, 10.0, 18.0), body_col)
		draw_rect(Rect2(kx + facing * 24.0 - 5.0, gy - 48.0, 12.0, 10.0), body_col)
		draw_rect(Rect2(kx + facing * 22.0 - 4.0, gy - 52.0, 4.0, 6.0), dark)
		draw_rect(Rect2(kx + facing * 16.0 - 4.0, gy - 44.0, 4.0, 12.0), dark)
		draw_rect(Rect2(kx + facing * 29.0 - 2.0, gy - 45.0, 3.0, 3.0), Color(0.08, 0.06, 0.05))
		draw_rect(Rect2(kx - 14.0, saddle_y, 28.0, 6.0), Color(0.58, 0.18, 0.20))
		draw_rect(Rect2(kx - 14.0, saddle_y, 28.0, 2.0), Color(0.92, 0.76, 0.32))

	# ---------------- Crown Prince (세자) riding pose ----------------
	var body_y := gy - 30.0 - bob
	# cape flowing behind, fluttering with motion
	var flutter := sin(anim_time * (10.0 if moving else 2.4)) * (4.0 if moving else 1.5)
	var cape_x0 := kx - facing * 8.0
	draw_colored_polygon(PackedVector2Array([
		Vector2(cape_x0, body_y - 26.0),
		Vector2(cape_x0 - facing * (16.0 + flutter * 0.5), body_y - 10.0 + flutter),
		Vector2(cape_x0 - facing * (12.0 + flutter), body_y + 12.0),
		Vector2(cape_x0, body_y + 2.0),
	]), Color(0.06, 0.09, 0.22))
	draw_colored_polygon(PackedVector2Array([
		Vector2(cape_x0, body_y - 22.0),
		Vector2(cape_x0 - facing * (9.0 + flutter * 0.3), body_y - 8.0 + flutter * 0.6),
		Vector2(cape_x0 - facing * 7.0, body_y + 4.0),
		Vector2(cape_x0, body_y - 2.0),
	]), Color(0.11, 0.17, 0.36))
	# far leg
	draw_rect(Rect2(kx + facing * 6.0 - 3.0, body_y + 2.0, 6.0, 16.0), Color(0.09, 0.12, 0.24))
	draw_rect(Rect2(kx + facing * 6.0 - 4.0, body_y + 16.0, 8.0, 5.0), Color(0.07, 0.07, 0.09))
	# robe torso (indigo/azure 세자 도포)
	draw_rect(Rect2(kx - 11.0, body_y - 26.0, 22.0, 28.0), Color(0.16, 0.28, 0.56))
	draw_rect(Rect2(kx - 11.0, body_y - 26.0, 5.0, 28.0), Color(0.10, 0.18, 0.40))
	draw_rect(Rect2(kx + 4.0, body_y - 24.0, 6.0, 20.0), Color(0.24, 0.38, 0.66))
	# white collar (V)
	draw_rect(Rect2(kx + facing * 3.0 - 2.0, body_y - 26.0, 5.0, 4.0), Color(0.94, 0.92, 0.84))
	draw_rect(Rect2(kx + facing * 1.0 - 2.0, body_y - 23.0, 3.0, 5.0), Color(0.94, 0.92, 0.84))
	# roundel (세자 보: gold ring + azure center)
	draw_circle(Vector2(kx + facing * 2.0, body_y - 15.0), 4.0, Color(0.95, 0.80, 0.36))
	draw_circle(Vector2(kx + facing * 2.0, body_y - 15.0), 2.2, Color(0.20, 0.40, 0.70))
	# jade belt (옥대)
	draw_rect(Rect2(kx - 11.0, body_y - 3.0, 22.0, 3.0), Color(0.70, 0.86, 0.78))
	draw_rect(Rect2(kx + facing * 4.0 - 2.0, body_y - 4.0, 4.0, 5.0), Color(0.95, 0.80, 0.36))
	# near leg on mount flank + boot
	draw_rect(Rect2(kx - facing * 2.0 - 4.0, body_y + 2.0, 8.0, 14.0), Color(0.13, 0.22, 0.46))
	draw_rect(Rect2(kx - facing * 2.0 - 5.0, body_y + 14.0, 10.0, 5.0), Color(0.07, 0.07, 0.09))
	# arm holding reins
	draw_rect(Rect2(kx + facing * 8.0 - 3.0, body_y - 22.0, 10.0, 5.0), Color(0.18, 0.30, 0.58))
	draw_rect(Rect2(kx + facing * 16.0 - 2.0, body_y - 21.0, 4.0, 4.0), Color(0.95, 0.82, 0.68))
	draw_line(Vector2(kx + facing * 18.0, body_y - 19.0), Vector2(kx + facing * 28.0, gy - 44.0), Color(0.16, 0.12, 0.08), 1.5)
	# head
	draw_rect(Rect2(kx - 6.0, body_y - 37.0, 13.0, 11.0), Color(0.95, 0.82, 0.68))
	draw_rect(Rect2(kx + facing * 4.0 - 3.0, body_y - 33.0, 3.0, 3.0), Color(0.10, 0.08, 0.08))
	# ikseongwan (익선관): dark cap + two wings + gold pin
	draw_rect(Rect2(kx - 7.0, body_y - 44.0, 15.0, 8.0), Color(0.10, 0.12, 0.22))
	draw_rect(Rect2(kx - 7.0, body_y - 44.0, 15.0, 2.0), Color(0.20, 0.24, 0.38))
	draw_colored_polygon(PackedVector2Array([
		Vector2(kx - facing * 6.0, body_y - 40.0),
		Vector2(kx - facing * 12.0, body_y - 50.0),
		Vector2(kx - facing * 3.0, body_y - 42.0),
	]), Color(0.16, 0.18, 0.30))
	draw_colored_polygon(PackedVector2Array([
		Vector2(kx - facing * 1.0, body_y - 41.0),
		Vector2(kx - facing * 8.0, body_y - 53.0),
		Vector2(kx + facing * 1.0, body_y - 43.0),
	]), Color(0.16, 0.18, 0.30))
	draw_rect(Rect2(kx - 5.0, body_y - 42.0, 11.0, 2.0), Color(0.95, 0.80, 0.36))
	# protection talisman aura
	if has_protection_talisman:
		draw_circle(Vector2(kx, body_y - 16.0), 40.0, Color(0.45, 0.95, 0.80, 0.16))
	# royal seal carried on the back
	if has_royal_seal:
		draw_rect(Rect2(kx - facing * 14.0 - 4.0, body_y - 20.0, 8.0, 10.0), Color(1.0, 0.92, 0.32))
	# nameplate
	_draw_nameplate(kx, body_y - 52.0, "주머니 가득" if is_pouch_full() else "세자", Color(1.0, 0.46, 0.42) if is_pouch_full() else Color(0.78, 0.90, 1.0))
	# yeopjeon stack beside
	var stack_n := mini(6, int(ceil(float(king_coins) / 3.0)))
	for si in range(stack_n):
		_draw_yeopjeon(Vector2(kx - 24.0, body_y - 16.0 - float(si) * 6.0), 4.5)


func _draw_hidden_shrine() -> void:
	if hidden_shrine.is_empty():
		return
	var sx := float(hidden_shrine["x"])
	var gy := ground_y
	var opened := bool(hidden_shrine.get("opened", false))
	# small stone altar + roofed shrine
	draw_rect(Rect2(sx - 26.0, gy - 10.0, 52.0, 10.0), Color(0.46, 0.44, 0.42))
	draw_rect(Rect2(sx - 18.0, gy - 40.0, 36.0, 30.0), Color(0.52, 0.44, 0.36) if not opened else Color(0.60, 0.54, 0.42))
	draw_rect(Rect2(sx - 10.0, gy - 32.0, 20.0, 22.0), Color(0.18, 0.14, 0.12))
	draw_rect(Rect2(sx - 28.0, gy - 52.0, 56.0, 12.0), Color(0.24, 0.26, 0.32))
	draw_rect(Rect2(sx - 18.0, gy - 60.0, 36.0, 8.0), Color(0.28, 0.30, 0.36))
	if opened:
		# offering candles & glow
		draw_circle(Vector2(sx, gy - 40.0), 46.0, Color(1.0, 0.72, 0.36, 0.14 + 0.03 * sin(anim_time * 6.0)))
		draw_rect(Rect2(sx - 8.0, gy - 24.0, 3.0, 7.0), Color(1.0, 0.88, 0.52))
		draw_rect(Rect2(sx + 5.0, gy - 24.0, 3.0, 7.0), Color(1.0, 0.88, 0.52))
		_draw_nameplate(sx, gy - 68.0, "성황당(축복)", Color(1.0, 0.92, 0.70))
	else:
		draw_circle(Vector2(sx + 18.0, gy - 44.0 + sin(anim_time * 2.4) * 4.0), 3.5, Color(0.70, 1.0, 0.70))
		_draw_nameplate(sx, gy - 68.0, "오래된 성황당(%d)" % int(hidden_shrine["cost"]), Color(0.86, 1.0, 0.86))
		_draw_cost_pips(sx, gy - 98.0, int(hidden_shrine["coins"]), int(hidden_shrine["cost"]))


func _draw_dice_board() -> void:
	if dice_board.is_empty():
		return
	var dx := float(dice_board["x"])
	var gy := ground_y
	draw_rect(Rect2(dx - 30.0, gy - 22.0, 60.0, 8.0), Color(0.44, 0.32, 0.20))
	draw_rect(Rect2(dx - 26.0, gy - 30.0, 6.0, 8.0), Color(0.36, 0.26, 0.16))
	draw_rect(Rect2(dx + 20.0, gy - 30.0, 6.0, 8.0), Color(0.36, 0.26, 0.16))
	# dice cups / dice faces
	draw_rect(Rect2(dx - 14.0, gy - 36.0, 12.0, 12.0), Color(0.92, 0.88, 0.78))
	draw_rect(Rect2(dx + 4.0, gy - 36.0, 12.0, 12.0), Color(0.92, 0.88, 0.78))
	draw_rect(Rect2(dx - 11.0, gy - 33.0, 3.0, 3.0), Color(0.70, 0.16, 0.16))
	draw_rect(Rect2(dx + 9.0, gy - 30.0, 3.0, 3.0), Color(0.16, 0.16, 0.40))
	draw_rect(Rect2(dx + 13.0, gy - 33.0, 3.0, 3.0), Color(0.16, 0.16, 0.40))
	# signpost
	draw_rect(Rect2(dx - 2.0, gy - 64.0, 3.0, 34.0), Color(0.34, 0.26, 0.16))
	draw_rect(Rect2(dx - 28.0, gy - 78.0, 56.0, 16.0), Color(0.60, 0.44, 0.24))
	_draw_nameplate(dx, gy - 82.0, "저잣거리 주사위(%d)" % int(dice_board["cost"]), Color(1.0, 0.86, 0.62))


func _draw_fire_master() -> void:
	if fire_master.is_empty() or not bool(fire_master.get("unlocked", false)):
		return
	var fx := float(fire_master["x"])
	var gy := ground_y
	draw_rect(Rect2(fx - 11.0, gy - 42.0, 22.0, 42.0), Color(0.46, 0.30, 0.20))
	draw_rect(Rect2(fx - 11.0, gy - 42.0, 7.0, 42.0), Color(0.34, 0.22, 0.14))
	draw_rect(Rect2(fx - 7.0, gy - 52.0, 14.0, 10.0), Color(0.94, 0.80, 0.66))
	draw_rect(Rect2(fx - 10.0, gy - 58.0, 20.0, 7.0), Color(0.20, 0.18, 0.16))
	draw_rect(Rect2(fx + 11.0, gy - 46.0, 14.0, 8.0), Color(0.24, 0.24, 0.28)) # hand cannon
	draw_rect(Rect2(fx + 22.0, gy - 44.0, 5.0, 4.0), Color(0.10, 0.10, 0.12))
	_draw_nameplate(fx, gy - 66.0, str(fire_master["name"]), Color(1.0, 0.74, 0.50))
