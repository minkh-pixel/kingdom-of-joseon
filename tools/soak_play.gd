extends SceneTree
## Sprint 30 (33번) 오류 전수 점검용 소크 테스트 — 헤드리스로 여러 날을 자동 플레이하며 예외·런타임 오류를 찾는다.
## 사용법: godot4 --headless --path . --script res://tools/soak_play.gd -- --days=40
## (출력에 SCRIPT ERROR / ERROR 가 나오면 실패. 마지막 줄 SOAK_OK 또는 SOAK_FAIL)

var days := 40
var main: Node2D
var act_count := 0
var tour := false


func _init() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--days="):
			days = int(arg.substr(7))
		elif arg == "--tour":
			tour = true
	var scene: PackedScene = load("res://scenes/Main.tscn")
	main = scene.instantiate()
	main.is_headless_test = true
	root.add_child(main)
	main._ready()
	main.has_quarry_tech = true
	main.restart_game()
	main.game_started = true
	if tour:
		main.debug_mode = true
	main.wildlife.clear()
	main.campfire_wildlife_timer = 0.5
	var actions: int = 0
	var start_day: int = int(main.day)
	var day_log: Array[String] = []
	var guard: int = 0
	while main.day - start_day < days and guard < 200000 and not main.is_game_over:
		guard += 1
		main.step_simulation(0.1)
		if guard % 12 == 0:
			actions += _act()
		if guard % 3000 == 0:
			day_log.append("day=%d region=%d phase=%d coins=%d units=%d dok=%d" % [main.day, main.region_idx, main.phase, main.king_coins, main.units.size(), main.dokkaebis.size()])
		if main.is_victory and not main.post_victory_explore:
			# 섬 완수 → 다음 섬으로 출항 시도
			main.post_victory_explore = true
			var moved := false
			for ri in range(main.region_idx + 1, main.get_region_count()):
				if main.is_island_unlocked(ri):
					main.sail_to_region(ri)
					moved = true
					break
			if not moved:
				break
		if main.is_game_over:
			day_log.append("game_over at day=%d → restart_game" % int(main.day))
			main.restart_game()
			main.game_started = true
			if tour:
				main.debug_mode = true
	for l in day_log:
		print("SOAK_PROGRESS ", l)
	print("SOAK_DONE day_reached=%d region=%d actions=%d game_over=%s victory=%s guard=%d" % [main.day, main.region_idx, actions, str(main.is_game_over), str(main.is_victory), guard])
	quit(0)


func _act() -> int:
	act_count += 1
	# 다양한 시스템을 골고루 건드린다: 비용 슬롯(성벽·망루·논·전초·상점), 금고, 상인, 주사위, 성황당, 탈것, 동반자
	var targets: Array = []
	for w in main.walls:
		targets.append(float(w["x"]))
	for t in main.towers:
		targets.append(float(t["x"]))
	for fp in main.farm_plots:
		targets.append(float(fp["x"]))
	for op in main.outposts:
		targets.append(float(op["x"]))
	for f in main.fire_carts:
		targets.append(float(f["x"]))
	for s in main.shops:
		targets.append(float(s["x"]))
	targets.append(main.vault_x)
	targets.append(float(main.peddler.get("x", 0.0)))
	targets.append(float(main.dice_board.get("x", 0.0)))
	targets.append(float(main.hidden_shrine.get("x", 0.0)))
	if not main.companion_site.is_empty():
		targets.append(float(main.companion_site["x"]))
	for ms in main._mount_sites_runtime:
		targets.append(float(ms["x"]))
	var n: int = 0
	var idx: int = (Time.get_ticks_usec() + int(main.day) * 7 + int(main.units.size())) % maxi(1, targets.size())
	for k in range(3):
		if targets.is_empty():
			break
		main.king_x = clampf(float(targets[(idx + k) % targets.size()]), main.world_min_x + 60.0, main.world_max_x - 60.0)
		if main.king_coins < 8:
			main.king_coins = 16
		if main.drop_coin():
			n += 1
	# 가끔 특수 능력·주사위·행상인 등 다른 시스템도
	if act_count % 30 == 0:
		main.use_mount_special()
		main.roll_dice()
		main.open_peddler_bundle()
		main.pray_statue(0)
		if main.has_method("_do_promote_officer"):
			main._do_promote_officer()
		main.use_signpost_return()
	if tour and act_count % 250 == 0 and main.region_idx < 3:
		main.apply_debug_action("next_region")
		main.game_started = true
	if act_count % 70 == 0:
		# 세이브 라운드트립
		main._serialize_state()
		main._autosave("soak")
		main.load_game()
		main.game_started = true
	return n
