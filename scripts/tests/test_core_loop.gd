extends SceneTree

## Cumulative Regression Test Suite for Kingdom of Joseon
## Covers:
## - [v0] Balance & State Machine & Autosave (20 checks)
## - [Sprint 3] Wildlife hunting, farming, General AI (궁장), Hidden Piece (고목) (12 checks)
## - [Sprint 4] Peddler's Bundle gamble (보부상 봇짐): cost, EV, daily cap, cooldown, dud dokkaebi (8 checks)

var failures: Array[String] = []
var passed := 0


func _init() -> void:
	var scene: PackedScene = load("res://scenes/Main.tscn")
	if scene == null:
		printerr("FAIL: Could not load res://scenes/Main.tscn")
		quit(1)
		return

	var main: Node2D = scene.instantiate()
	main.is_headless_test = true
	root.add_child(main)
	main._ready()

	# =========================================================
	# [v0] Balance, State Machine, First Build, First Night, Seal Loss
	# =========================================================
	_assert(main.king_coins == 8 and main.king_max_coins == 20, "v0: King starts with 8/20 coins")
	_assert(is_equal_approx(main.get_dokkaebi_speed(), main.king_speed * 0.6), "v0: Dokkaebi speed is 0.6x king speed")
	_assert(main.get_wave_count_for_day(1) == 2, "v0: Night 1 wave count = 2")
	_assert(main.get_wave_count_for_day(2) == 4, "v0: Night 2 wave count = 4")
	_assert(main.get_wave_count_for_day(15) == 20, "v0: Night wave capped at 20")
	_assert(is_equal_approx(main.day_duration, 120.0), "v0: Day duration is 120s")
	_assert(is_equal_approx(main.dusk_warning_sec, 10.0), "v0: Dusk warning is 10s")
	_assert(is_equal_approx(main.night_duration, 90.0), "v0: Night duration is 90s")
	_assert(main.has_royal_seal == true, "v0: Starts with royal seal")

	# Movement right to wall_R (x=340) & first build (cost 1)
	var time_to_build := 0.0
	main.move_input_override = 1.0
	while absf(main.king_x - 340.0) > 20.0 and time_to_build < 5.0:
		main.step_simulation(0.1)
		time_to_build += 0.1
	main.move_input_override = 0.0
	_assert(main.drop_coin() == true, "v0: Dropped 1 coin at right wall")
	_assert(int(main.walls[1]["tier"]) == 1, "v0: Right wall upgraded to tier 1")
	_assert(time_to_build < 2.0, "v0: First build reachable quickly (%.2fs)" % time_to_build)
	_assert(main.autosave_events.size() >= 1, "v0: Autosave fired on build completion")

	# Build left wall too & verify tower cost = 3
	main.king_x = -340.0
	main.drop_coin()
	_assert(int(main.walls[0]["tier"]) == 1, "v0: Left wall upgraded to tier 1")
	main.king_x = -270.0
	main.drop_coin()
	main.drop_coin()
	main.drop_coin()
	_assert(int(main.towers[0]["tier"]) == 1, "v0: Left tower built (cost 3)")

	# Recruit vagrant (cost 1)
	var vag_before: int = main.count_units(main.Job.VAGRANT)
	main.king_coins = 8
	main.king_x = -690.0
	main.drop_coin()
	_assert(main.count_units(main.Job.VAGRANT) == vag_before - 1, "v0: Vagrant recruited with 1 coin")

	# State machine: DAY -> DUSK_WARNING -> NIGHT -> DAWN_SUMMARY -> DAY
	main.phase_timer = main.dusk_warning_sec - 0.1
	main.step_simulation(0.1)
	_assert(main.phase == main.Phase.DUSK_WARNING, "v0: Entered DUSK_WARNING")
	main.phase_timer = 0.05
	main.step_simulation(0.1)
	_assert(main.phase == main.Phase.NIGHT, "v0: Entered NIGHT")
	_assert(main.autosave_events.has("night_start_d1"), "v0: Autosave fired on night start")

	# Clear night & verify DAWN_SUMMARY -> DAY
	main.wave_spawn_queue = 0
	main.night_dokkaebi_spawned = 2
	main.dokkaebis.clear()
	main.step_simulation(0.1)
	_assert(main.phase == main.Phase.DAWN_SUMMARY and main.last_dawn_summary != "", "v0: Entered DAWN_SUMMARY with text")
	main.phase_timer = 0.05
	main.step_simulation(0.1)
	_assert(main.phase == main.Phase.DAY and main.day == 2, "v0: Transitioned to Day 2")

	# =========================================================
	# [Sprint 3] Wildlife Hunting, Farming, General AI, Hidden Tree
	# =========================================================
	var hunted_before: int = main.total_wildlife_hunted
	var hunt_coins_before: int = main.total_hunt_coins
	main.wildlife.clear()
	main._spawn_wildlife("rabbit", -40.0)
	main._spawn_wildlife("deer", -30.0)
	for _i in range(80):
		main.step_simulation(0.1)
	_assert(main.total_wildlife_hunted >= hunted_before + 2, "S3: Archer hunted rabbit & deer")
	_assert(main.total_hunt_coins >= hunt_coins_before + 4, "S3: Hunt coins >= +4 (rabbit 1 + deer 3)")

	# Farming loop
	main.king_coins = 10
	main.king_x = -190.0
	main.drop_coin()
	main.drop_coin()
	main.drop_coin()
	_assert(main.farm_plots[0]["built"] == true, "S3: Farm plot built (cost 3)")
	main._spawn_unit(main.Job.FARMER, -190.0)
	var farm_coins_before: int = main.total_farm_coins
	for _i in range(250):
		main.step_simulation(0.1)
	_assert(main.total_farm_coins >= farm_coins_before + 1, "S3: Farmer harvested income from built farm")

	# General AI (궁장): follows king during day
	main.king_x = 180.0
	for _i in range(20):
		main.step_simulation(0.1)
	_assert(absf(float(main.general["x"]) - main.king_x) < 90.0, "S3: General follows king during DAY")

	# General AI: defends weakest wall at night
	main.walls[0]["tier"] = 2
	main.walls[0]["max_hp"] = 70.0
	main.walls[0]["hp"] = 70.0
	main.walls[1]["tier"] = 1
	main.walls[1]["max_hp"] = 30.0
	main.walls[1]["hp"] = 10.0
	main.phase_timer = 0.05
	main.step_simulation(0.1) # NIGHT
	for _i in range(30):
		main.step_simulation(0.1)
	_assert(int(main.general["target_wall_idx"]) == 1, "S3: General picked weaker wall (wall_R) at NIGHT")

	# General AI: telegraph bubble -> impulse chase
	main.trigger_general_impulse(1.0)
	_assert(int(main.general["state"]) == main.GeneralState.WARN_IMPULSE and str(main.general["bubble"]) != "", "S3: General shows telegraph bubble")
	var pre_chase_x: float = float(main.general["x"])
	for _i in range(35):
		main.step_simulation(0.1)
	_assert(int(main.general["state"]) == main.GeneralState.IMPULSE_CHASE and float(main.general["x"]) > pre_chase_x + 40.0, "S3: General executes impulse chase")

	# Hidden Piece (고목): 3 coins -> 1-time protection talisman
	main.king_coins = 5
	main.king_x = float(main.hidden_tree["x"])
	main.drop_coin()
	main.drop_coin()
	main.drop_coin()
	_assert(main.hidden_tree["opened"] == true, "S3: Hidden old tree opened (cost 3)")
	_assert(main.has_protection_talisman == true, "S3: Received 1-time protection talisman")

	var coins_before_hit: int = main.king_coins
	main.king_invuln = 0.0
	main.damage_king()
	_assert(main.has_protection_talisman == false, "S3: Talisman consumed on hit")
	_assert(main.king_coins == coins_before_hit and main.has_royal_seal == true, "S3: No coin or royal seal lost with talisman")

	# =========================================================
	# [Sprint 4] Gamble 1: Peddler's Bundle (보부상 봇짐)
	# =========================================================
	var ev: float = main.get_peddler_expected_value()
	var cost: int = int(main.peddler["cost"])
	print("INFO: Peddler cost=%d, EV=%.2f (return=%.1f%%)" % [cost, ev, (ev / float(cost)) * 100.0])
	_assert(cost == 3, "S4: Peddler bundle fixed price = 3 coins")
	_assert(bool(main.balance.get_value("peddler", "in_game_coins_only", false)) == true, "S4: Peddler uses in-game coins only")
	_assert(ev <= float(cost) and ev >= float(cost) * 0.75, "S4: Peddler EV is neutral to slightly negative (%.2f)" % ev)

	# Dud outcome spawns weak dokkaebi without blocking game
	main.king_coins = 15
	main.peddler["purchases_today"] = 0
	main.peddler["cooldown_left"] = 0.0
	var dok_before: int = main.dokkaebis.size()
	var r1: Dictionary = main.open_peddler_bundle("dud_dokkaebi")
	_assert(r1["ok"] == true and main.dokkaebis.size() == dok_before + 1, "S4: Dud spawns dokkaebi near peddler")
	_assert(main.can_buy_peddler_bundle() == false, "S4: Cooldown blocks immediate re-purchase")

	# Wait cooldown -> buy 2nd & 3rd -> daily cap reached
	main.peddler["cooldown_left"] = 0.0
	var r2: Dictionary = main.open_peddler_bundle("small_coins")
	_assert(r2["ok"] == true, "S4: 2nd bundle purchase succeeded")
	main.peddler["cooldown_left"] = 0.0
	var r3: Dictionary = main.open_peddler_bundle("jackpot_coins")
	_assert(r3["ok"] == true, "S4: 3rd bundle purchase succeeded")
	main.peddler["cooldown_left"] = 0.0
	var r4: Dictionary = main.open_peddler_bundle("big_coins")
	_assert(r4["ok"] == false, "S4: Daily cap (3) blocks 4th purchase")

	# =========================================================
	# [Sprint 5] Officer Squad Portal Attack & Mounts (말/해태)
	# =========================================================
	main.king_coins = 20
	main._spawn_unit(main.Job.ARCHER, 100.0)
	_assert(main.promote_officer() == true, "S5: Promoted archer to OFFICER (cost 4)")
	_assert(main.count_units(main.Job.OFFICER) >= 1, "S5: Officer unit active")
	_assert(main.command_squad_attack_portal(1) == true, "S5: Squad ordered to attack right portal")
	var cw_before: int = main.counter_wave_triggered_count
	var off_idx: int = main._find_closest_unit(main.king_x, main.Job.OFFICER)
	main.units[off_idx]["x"] = float(main.portals[1]["x"]) - 100.0
	for _i in range(220):
		if main.portals[1]["destroyed"]:
			break
		main.step_simulation(0.1)
	_assert(main.portals[1]["destroyed"] == true, "S5: Squad destroyed right portal")
	_assert(main.counter_wave_triggered_count == cw_before + 1, "S5: Counterattack wave triggered on portal destruction")

	# Mounts: Horse -> Haetae stats, swap, specials
	_assert(main.current_mount == "horse" and is_equal_approx(main.king_speed, 260.0), "S5: Default mount is horse (speed 260)")
	var pre_sprint_x: float = main.king_x
	main.king_facing = 1.0
	var sp_h: Dictionary = main.use_mount_special()
	_assert(sp_h["ok"] == true and main.king_x > pre_sprint_x, "S5: Horse sprint burst moves king forward")
	main.king_coins = 10
	_assert(main.switch_mount("haetae") == true, "S5: Unlocked and switched to Haetae (cost 4)")
	_assert(main.king_speed > 260.0 and main.mount_max_stamina > 100.0, "S5: Haetae is faster and has higher stamina")
	main.dokkaebis.append({"side": 1, "x": main.king_x + 50.0, "hp": 3.0, "max_hp": 3.0, "attack_timer": 1.0})
	var sp_ht: Dictionary = main.use_mount_special()
	_assert(sp_ht["ok"] == true and int(sp_ht.get("hits", 0)) >= 1, "S5: Haetae flame roar damages nearby dokkaebi")

	# Game over check (royal seal dropped & hit again)
	main.has_protection_talisman = false
	main.king_coins = 0
	main.has_royal_seal = true
	main.king_invuln = 0.0
	main.damage_king()
	_assert(main.royal_seal_dropped == true, "v0: Royal seal dropped when hit at 0 coins")
	main.king_invuln = 0.0
	main.damage_king()
	_assert(main.is_game_over == true, "v0: Game over triggered when hit without seal")

	# =========================================================
	# [Sprint 6] Readability, Korean Font, Yeopjeon & Tap-to-Move
	# =========================================================
	main.is_game_over = false
	_assert(main.KOREAN_FONT != null and main.KOREAN_FONT.has_char(0xC5FD), "S6: Korean font loaded with '엽' glyph")
	_assert("엽전" in main.get_hud_summary_text(), "S6: HUD uses '엽전' terminology")
	_assert("엽전" in main.last_dawn_summary, "S6: Dawn summary uses '엽전' terminology")

	# Screen-wide tap left of king -> moves left
	var kx0: float = main.king_x
	_assert(main.handle_world_pointer_press(Vector2(200, 360), 640.0) == true, "S6: Left screen tap accepted")
	for _i in range(4):
		main.step_simulation(0.1)
	main.handle_world_pointer_release()
	_assert(main.king_x < kx0 - 20.0, "S6: Left screen tap moves king left")

	# Screen-wide short tap right of king -> nudges right
	var kx1: float = main.king_x
	_assert(main.handle_world_pointer_press(Vector2(900, 360), 640.0) == true, "S6: Right screen tap accepted")
	main.handle_world_pointer_release()
	for _i in range(3):
		main.step_simulation(0.1)
	_assert(main.king_x > kx1 + 10.0, "S6: Short tap nudges king right")
	_assert(main.ripple_timer >= 0.0, "S6: Ripple/arrow feedback tracked")

	# Drop button priority (never triggers movement)
	main.btn_drop = Button.new()
	main.btn_drop.position = Vector2(1000, 596)
	main.btn_drop.size = Vector2(256, 100)
	main.btn_drop.visible = true
	main.add_child(main.btn_drop)
	var pressed_on_btn: bool = main.handle_world_pointer_press(Vector2(1100, 640), 640.0)
	_assert(pressed_on_btn == false, "S6: Drop button takes priority over movement")

	# =========================================================
	# [Sprint 7] Hold-to-drop, partial progress retention, pouch UI
	# =========================================================
	main.king_coins = 6
	main.king_x = 450.0 # unbuilt farm plot (cost 3)
	main.farm_plots[1]["built"] = false
	main.farm_plots[1]["coins"] = 0
	main.drop_btn_held = true
	main.drop_hold_timer = 0.05
	main.step_simulation(0.1) # drops 1st coin
	main.drop_btn_held = false
	_assert(int(main.farm_plots[1]["coins"]) == 1 and main.farm_plots[1]["built"] == false, "S7: Partial yeopjeon investment kept at site (1/3)")
	main.king_x = 0.0 # walk away
	main.step_simulation(0.2)
	_assert(int(main.farm_plots[1]["coins"]) == 1, "S7: Partial progress persists after walking away")
	main.king_x = 450.0
	main.drop_btn_held = true
	main.drop_hold_timer = 0.01
	main.step_simulation(0.1) # 2nd coin
	main.drop_hold_timer = 0.01
	main.step_simulation(0.1) # 3rd coin -> completes farm!
	main.drop_btn_held = false
	_assert(main.farm_plots[1]["built"] == true, "S7: Hold-to-drop completes build when cost reached")

	# =========================================================
	# [Sprint 8] Pouch System (20->30->40, jade 3 slots, vault, hit drop)
	# =========================================================
	main.day = 1
	main.pouch_tier = 0
	main.pouch_capacity = 20
	main.king_coins = 0
	main.king_jades = 0
	main.vault_coins = 0
	main.vault_jades = 0
	_assert(main.add_jade(1) == false, "S8: No jade allowed on Day 1 (early onboarding care)")
	main.day = 2
	_assert(main.add_jade(3) == true, "S8: Day 2 added 3 jades (9 slots used)")
	_assert(main.get_pouch_used() == 9 and main.get_pouch_free() == 11, "S8: 3 jades = 9 slots -> max 11 yeopjeon left")
	_assert(main.add_yeopjeon(15) == 11, "S8: Pouch caps yeopjeon pickup at 11 when holding 3 jades")
	_assert(main.is_pouch_full() == true, "S8: Pouch reports FULL at 20/20")

	# Full pouch leaves dropped yeopjeon on the ground
	main.dropped_coins.clear()
	main.dropped_coins.append({"x": main.king_x, "age": 2.0, "claimed": false})
	main._update_dropped_coins(0.1)
	_assert(main.dropped_coins.size() == 1, "S8: Full pouch leaves yeopjeon on ground")

	# Vault deposit frees space
	_assert(main.deposit_jade_to_vault() == true and main.vault_jades == 1 and main.get_pouch_free() == 3, "S8: Depositing 1 jade frees 3 slots")
	_assert(main.deposit_coin_to_vault(4) == 4 and main.vault_coins == 4, "S8: Deposited 4 yeopjeon to Hojo vault")
	_assert(main.withdraw_coin_from_vault(2) == 2 and main.vault_coins == 2, "S8: Withdrew 2 yeopjeon from Hojo vault")

	# Upgrade pouch 20 -> 30 -> 40
	main.king_coins = 10
	_assert(main.upgrade_pouch() == true and main.pouch_capacity == 30, "S8: Upgraded pouch 20 -> 30")
	main.king_coins = 12
	_assert(main.upgrade_pouch() == true and main.pouch_capacity == 40, "S8: Upgraded pouch 30 -> 40")

	# Hit drops recoverable yeopjeon (hit_drop_coins = 2)
	main.dropped_coins.clear()
	main.has_protection_talisman = false
	main.king_coins = 5
	main.king_invuln = 0.0
	main.damage_king()
	_assert(main.king_coins == 3 and main.dropped_coins.size() == 2, "S8: Hit drops 2 recoverable yeopjeon")

	main.queue_free()

	if failures.is_empty():
		print("PASS: Cumulative regression %d/%d checks passed!" % [passed, passed])
		quit(0)
	else:
		for f in failures:
			printerr("FAIL: %s" % f)
		printerr("SUMMARY: %d passed, %d failed" % [passed, failures.size()])
		quit(1)


func _assert(cond: bool, label: String) -> void:
	if cond:
		passed += 1
		print("[OK] %s" % label)
	else:
		failures.append(label)
		printerr("[FAIL] %s" % label)
