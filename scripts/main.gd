extends Node2D

## 킹덤오브조선 (Kingdom of Joseon) - Sprint 3 Vertical Slice Core
## Includes:
## - v0 balance & state machine (DAY -> DUSK_WARNING -> NIGHT -> DAWN_SUMMARY -> DAY)
## - Autosave on build completion & day/night transitions
## - Actual wildlife hunting entities (토끼 1, 사슴 3) & farming economy (논 1/20s/칸)
## - General AI (장수: 궁장) - follows king, defends weakest wall at night, telegraph bubble before impulse chase
## - Hidden Piece (고목) - coin investment unlocks 1-time protection talisman (1회 보호 부적)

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
var has_royal_seal := true # 어보 (옥새)
var has_protection_talisman := false # 1회 보호 부적
var royal_seal_dropped := false
var royal_seal_x := 0.0
var king_invuln := 0.0
var move_input_override := 0.0

# Touch state
var touch_left_held := false
var touch_right_held := false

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
var hud_label: Label
var status_label: Label
var banner_label: Label
var btn_drop: Button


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
	has_royal_seal = true
	has_protection_talisman = false
	royal_seal_dropped = false
	royal_seal_x = 0.0
	king_invuln = 0.0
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

	# Fixed-slot walls (흙더미 자리: 1 -> 3 -> 6)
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
		{"id": "shop_bow", "label": "활(2)", "x": -110.0, "job": Job.ARCHER, "cost": int(balance.get_value("costs", "tool_bow", 2)), "stock": 0},
		{"id": "shop_hammer", "label": "망치(3)", "x": 110.0, "job": Job.BUILDER, "cost": int(balance.get_value("costs", "tool_hammer", 3)), "stock": 0},
		{"id": "shop_scythe", "label": "낫(2)", "x": 190.0, "job": Job.FARMER, "cost": int(balance.get_value("costs", "tool_scythe", 2)), "stock": 0},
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

	# Hidden piece: Old Tree (고목) -> coin investment gives 1-time protection talisman
	hidden_tree = {
		"id": "old_tree",
		"x": -820.0,
		"cost": int(balance.get_value("costs", "hidden_tree_cost", 3)),
		"coins": 0,
		"opened": false,
		"hint": "반딧불이 맴도는 고목",
	}
	# Gamble 1: Peddler's Bundle (보부상 봇짐) - in-game coins only, daily cap & cooldown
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
		"x": -30.0,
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


func _setup_camera_and_hud() -> void:
	ThemeDB.fallback_font = KOREAN_FONT
	cam = Camera2D.new()
	cam.position = Vector2(king_x, 360.0)
	add_child(cam)

	var layer := CanvasLayer.new()
	add_child(layer)

	hud_label = Label.new()
	hud_label.position = Vector2(20, 14)
	hud_label.add_theme_font_override("font", KOREAN_FONT)
	hud_label.add_theme_font_size_override("font_size", 20)
	layer.add_child(hud_label)

	status_label = Label.new()
	status_label.position = Vector2(20, 46)
	status_label.add_theme_font_override("font", KOREAN_FONT)
	status_label.add_theme_font_size_override("font_size", 16)
	layer.add_child(status_label)

	banner_label = Label.new()
	banner_label.position = Vector2(360, 90)
	banner_label.add_theme_font_override("font", KOREAN_FONT)
	banner_label.add_theme_font_size_override("font_size", 24)
	layer.add_child(banner_label)

	var left_btn := Button.new()
	left_btn.text = "◀ 이동"
	left_btn.position = Vector2(24, 580)
	left_btn.size = Vector2(180, 100)
	left_btn.add_theme_font_override("font", KOREAN_FONT)
	left_btn.add_theme_font_size_override("font_size", 22)
	left_btn.button_down.connect(func() -> void: touch_left_held = true)
	left_btn.button_up.connect(func() -> void: touch_left_held = false)
	layer.add_child(left_btn)

	btn_drop = Button.new()
	btn_drop.text = "동전 떨구기"
	btn_drop.position = Vector2(540, 580)
	btn_drop.size = Vector2(200, 100)
	btn_drop.add_theme_font_override("font", KOREAN_FONT)
	btn_drop.add_theme_font_size_override("font_size", 22)
	btn_drop.pressed.connect(drop_coin)
	layer.add_child(btn_drop)

	var right_btn := Button.new()
	right_btn.text = "이동 ▶"
	right_btn.position = Vector2(1076, 580)
	right_btn.size = Vector2(180, 100)
	right_btn.add_theme_font_override("font", KOREAN_FONT)
	right_btn.add_theme_font_size_override("font_size", 22)
	right_btn.button_down.connect(func() -> void: touch_right_held = true)
	right_btn.button_up.connect(func() -> void: touch_right_held = false)
	layer.add_child(right_btn)


func _process(delta: float) -> void:
	if is_headless_test:
		return
	step_simulation(delta)
	if cam != null:
		cam.position = Vector2(lerpf(cam.position.x, king_x, minf(1.0, delta * 6.0)), 360.0)
	_update_hud()
	queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if is_game_over:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_SPACE, KEY_DOWN, KEY_S]:
			drop_coin()


func _get_move_axis() -> float:
	if absf(move_input_override) > 0.01:
		return clampf(move_input_override, -1.0, 1.0)
	var axis := 0.0
	if touch_left_held or Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		axis -= 1.0
	if touch_right_held or Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		axis += 1.0
	return axis


func step_simulation(delta: float) -> void:
	if is_game_over:
		return

	if king_invuln > 0.0:
		king_invuln = maxf(0.0, king_invuln - delta)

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

	# 4. Dropped coins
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
			# Spawn 1 weak dud dokkaebi near peddler (does not block main progression)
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
	# Horse sprint burst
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
			king_coins = mini(king_max_coins, king_coins + 1)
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
					# Actively hunt nearest wildlife (토끼 1, 사슴 3)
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
		# Lower tier or lower HP ratio means weaker wall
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
				# If dokkaebi approaches closely, telegraph impulse once
				if not general.get("impulse_triggered", false) and _find_closest_dokkaebi(gx, 320.0) != -1:
					var e_idx := _find_closest_dokkaebi(gx, 320.0)
					trigger_general_impulse(signf(float(dokkaebis[e_idx]["x"]) - gx))
		GeneralState.FOLLOW_KING:
			if phase == Phase.NIGHT:
				general["state"] = GeneralState.DEFEND_WEAK_WALL
				general["target_wall_idx"] = _find_weakest_wall_idx()
			else:
				general["bubble"] = ""
				var follow_x := king_x - king_facing * 42.0
				general["x"] = move_toward(gx, follow_x, spd * delta)

	# General attacks nearby dokkaebi in any active state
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
	# Protection talisman absorbs 1 hit completely
	if has_protection_talisman:
		has_protection_talisman = false
		return
	if king_coins > 0:
		king_coins -= 1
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
	last_dawn_summary = "%d일차 밤 정산: 처치 %d/%d, 획득 +%d동전, 잔여 %d동전" % [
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


func _update_hud() -> void:
	if hud_label == null:
		return
	var p_str := "낮"
	match phase:
		Phase.DUSK_WARNING: p_str = "해질녘 (경고!)"
		Phase.NIGHT: p_str = "밤 (도깨비 습격)"
		Phase.DAWN_SUMMARY: p_str = "새벽 정산"
	var seal_str := "보유" if has_royal_seal else ("떨어짐!" if royal_seal_dropped else "상실")
	var tal_str := "보유" if has_protection_talisman else "없음"
	hud_label.text = "%d일차 · %s (%.0fs)  |  동전: %d/%d  |  어보: %s  |  부적: %s" % [
		day, p_str, maxf(0.0, phase_timer), king_coins, king_max_coins, seal_str, tal_str
	]
	if is_game_over:
		status_label.text = "패배: %s" % game_over_reason
	else:
		status_label.text = "방랑자 %d | 백성 %d | 활잡이 %d | 목수 %d | 농민 %d | 사냥감 %d | 도깨비 %d" % [
			count_units(Job.VAGRANT),
			count_units(Job.PEASANT),
			count_units(Job.ARCHER),
			count_units(Job.BUILDER),
			count_units(Job.FARMER),
			wildlife.size(),
			dokkaebis.size(),
		]
	if banner_label != null:
		if phase == Phase.DUSK_WARNING:
			banner_label.text = "곧 밤이 옵니다! 벽과 활잡이를 점검하세요."
		elif phase == Phase.DAWN_SUMMARY:
			banner_label.text = last_dawn_summary
		elif str(general.get("bubble", "")) != "":
			banner_label.text = "[%s] %s" % [general["name"], general["bubble"]]
		else:
			banner_label.text = ""


func _draw() -> void:
	var sky_col := Color(0.28, 0.36, 0.45)
	if phase == Phase.DUSK_WARNING:
		sky_col = Color(0.55, 0.34, 0.25)
	elif phase == Phase.NIGHT:
		sky_col = Color(0.09, 0.10, 0.18)
	elif phase == Phase.DAWN_SUMMARY:
		sky_col = Color(0.45, 0.42, 0.50)

	draw_rect(Rect2(world_min_x - 400, -200, (world_max_x - world_min_x) + 800, ground_y + 200), sky_col)
	draw_rect(Rect2(world_min_x - 400, ground_y, (world_max_x - world_min_x) + 800, 320), Color(0.24, 0.22, 0.18))

	draw_rect(Rect2(left_portal_x - 24, ground_y - 120, 48, 120), Color(0.55, 0.15, 0.55))
	draw_rect(Rect2(right_portal_x - 24, ground_y - 120, 48, 120), Color(0.55, 0.15, 0.55))
	draw_rect(Rect2(-24, ground_y - 36, 48, 36), Color(0.95, 0.55, 0.18))

	# Hidden piece: Old Tree (고목)
	var tree_col := Color(0.18, 0.55, 0.45) if hidden_tree.get("opened", false) else Color(0.32, 0.24, 0.16)
	draw_rect(Rect2(float(hidden_tree["x"]) - 20, ground_y - 110, 40, 110), tree_col)
	if not hidden_tree.get("opened", false):
		draw_circle(Vector2(float(hidden_tree["x"]), ground_y - 120), 6, Color(0.65, 1.0, 0.65))

	# Peddler (보부상 봇짐)
	draw_rect(Rect2(float(peddler["x"]) - 14, ground_y - 44, 28, 44), Color(0.75, 0.40, 0.78))
	draw_circle(Vector2(float(peddler["x"]) + 16, ground_y - 26), 10, Color(0.95, 0.78, 0.32))

	for s in shops:
		draw_rect(Rect2(float(s["x"]) - 22, ground_y - 54, 44, 54), Color(0.55, 0.42, 0.28))

	for fp in farm_plots:
		var col := Color(0.32, 0.52, 0.22) if fp.get("built", false) else Color(0.40, 0.35, 0.25)
		draw_rect(Rect2(float(fp["x"]) - 28, ground_y - 12, 56, 12), col)

	for w in walls:
		var tier := int(w["tier"])
		var h := 20.0 + float(tier) * 28.0
		var col := Color(0.45, 0.36, 0.25) if tier == 0 else (Color(0.65, 0.50, 0.30) if tier < 3 else Color(0.70, 0.72, 0.75))
		draw_rect(Rect2(float(w["x"]) - 16, ground_y - h, 32, h), col)

	for t in towers:
		var h := 24.0 if int(t["tier"]) == 0 else 110.0
		draw_rect(Rect2(float(t["x"]) - 18, ground_y - h, 36, h), Color(0.50, 0.44, 0.36))

	# Wildlife (토끼 / 사슴)
	for wl in wildlife:
		var is_deer := (str(wl["kind"]) == "deer")
		var sz := Vector2(22, 26) if is_deer else Vector2(12, 12)
		var col := Color(0.72, 0.52, 0.32) if is_deer else Color(0.92, 0.92, 0.92)
		draw_rect(Rect2(float(wl["x"]) - sz.x * 0.5, ground_y - sz.y, sz.x, sz.y), col)

	for u in units:
		var job := int(u["job"])
		var col := Color(0.7, 0.7, 0.7)
		match job:
			Job.VAGRANT: col = Color(0.55, 0.55, 0.55)
			Job.PEASANT: col = Color(0.90, 0.85, 0.70)
			Job.ARCHER: col = Color(0.25, 0.75, 0.35)
			Job.BUILDER: col = Color(0.25, 0.55, 0.90)
			Job.FARMER: col = Color(0.90, 0.75, 0.20)
		draw_rect(Rect2(float(u["x"]) - 8, ground_y - 34, 16, 34), col)

	for e in dokkaebis:
		draw_rect(Rect2(float(e["x"]) - 12, ground_y - 42, 24, 42), Color(0.88, 0.22, 0.26))

	for c in dropped_coins:
		draw_circle(Vector2(float(c["x"]), ground_y - 8), 6, Color(1.0, 0.84, 0.15))

	if royal_seal_dropped:
		draw_rect(Rect2(royal_seal_x - 10, ground_y - 20, 20, 20), Color(0.98, 0.88, 0.20))

	# General (궁장)
	draw_rect(Rect2(float(general["x"]) - 12, ground_y - 52, 24, 52), Color(0.30, 0.82, 0.90))

	# King (왕 + 어보 + 보호 부적 오라)
	if has_protection_talisman:
		draw_circle(Vector2(king_x, ground_y - 28), 34, Color(0.45, 0.95, 0.80, 0.35))
	draw_rect(Rect2(king_x - 14, ground_y - 54, 28, 54), Color(0.95, 0.80, 0.25))
	if has_royal_seal:
		draw_rect(Rect2(king_x - 8, ground_y - 66, 16, 12), Color(1.0, 0.95, 0.40))
