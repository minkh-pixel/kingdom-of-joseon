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
	_assert(main.switch_mount("haetae") == false and main.haetae_unlocked == false, "S5: Haetae locked before discovery at altar")
	main.king_x = float(main._get_mount_site_runtime("haetae")["x"])
	main.step_simulation(0.1)
	_assert(main.haetae_discovered == true, "S5: Haetae altar discovered by approaching (Sprint 13)")
	for _i in range(4):
		main.drop_coin()
	_assert(main.haetae_unlocked == true and main.switch_mount("haetae") == true, "S5: Unlocked and switched to Haetae (cost 4)")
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

	# =========================================================
	# [Sprint 9] Town center tiers, seasons/winter, fire cart, tower Lv.2, economy
	# =========================================================
	main.phase = main.Phase.DAY
	main.phase_timer = main.day_duration
	main.day = 1
	main.is_game_over = false
	main.town_center["tier"] = 1
	main.town_center["coins"] = 0
	_assert(main.get_town_tier() == 1 and main._town_label(1) == "모닥불", "S9: Town center starts at tier 1 (모닥불)")
	_assert(main.get_season_name() == "봄", "S9: Day 1 season is 봄")
	_assert(main.get_season_name(5) == "여름" and main.get_season_name(9) == "가을" and main.get_season_name(13) == "겨울" and main.get_season_name(17) == "봄", "S9: Season cycle rotates every 4 days")
	_assert(not main.can_upgrade_wall_to(3) and main.can_upgrade_wall_to(2), "S9: Wall Lv.3 locked at town tier 1 (Lv.2 open)")

	# Wall Lv.3 blocked before town tier 2
	main.walls[0]["tier"] = 2
	main.walls[0]["max_hp"] = 70.0
	main.walls[0]["hp"] = 70.0
	main.walls[0]["coins"] = 0
	main.king_coins = 20
	main.king_x = -340.0
	for _i in range(10):
		main.drop_coin()
	_assert(int(main.walls[0]["tier"]) == 2 and int(main.walls[0]["coins"]) == 0, "S9: Wall Lv.3 refuses yeopjeon while town tier < 2")
	main.dropped_coins.clear()

	# Town center -> tier 2 (8 coins)
	main.king_coins = 12
	main.town_center["coins"] = 0
	main.king_x = float(main.town_center["x"])
	for _i in range(8):
		main.drop_coin()
	_assert(main.get_town_tier() == 2, "S9: Town center upgraded to tier 2 (8 yeopjeon)")
	_assert(main.can_upgrade_wall_to(3) and main.can_upgrade_tower_to(2) and main.is_fire_cart_unlocked(1), "S9: Tier 2 unlocks wall Lv.3, tower Lv.2, fire cart")

	# Wall Lv.3 now buildable (8 coins)
	main.king_coins = 10
	main.king_x = -340.0
	main.walls[0]["coins"] = 0
	for _i in range(8):
		main.drop_coin()
	_assert(int(main.walls[0]["tier"]) == 3 and is_equal_approx(float(main.walls[0]["max_hp"]), 140.0), "S9: Wall upgraded to Lv.3 after town tier 2 (8 yeopjeon, HP 140)")

	# Fire cart site (left) 6 coins -> 화차
	var fc_idx := 0
	var fc_x := float(main.fire_carts[fc_idx]["x"])
	main.king_coins = 10
	main.king_x = fc_x
	main.fire_carts[fc_idx]["coins"] = 0
	for _i in range(6):
		main.drop_coin()
	_assert(int(main.fire_carts[fc_idx]["tier"]) == 1, "S9: Fire cart built at site (6 yeopjeon)")

	# Fire cart AoE bombard at night
	main.dropped_coins.clear()
	main.dokkaebis.clear()
	main.phase = main.Phase.NIGHT
	main.wave_spawn_queue = 0
	main.fire_carts[fc_idx]["attack_timer"] = 0.0
	main.dokkaebis.append({"side": -1, "x": fc_x - 220.0, "hp": 6.0, "max_hp": 6.0, "attack_timer": 1.0})
	main.step_simulation(0.1)
	_assert(main.dokkaebis.size() == 1 and float(main.dokkaebis[0]["hp"]) < 6.0, "S9: Fire cart bombards dokkaebi with AoE at night")
	main.dokkaebis.clear()
	main.phase = main.Phase.DAY

	# Town center -> tier 3 (16 coins), fire cart -> 신기전 (8 coins)
	main.king_coins = 30
	main.king_x = float(main.town_center["x"])
	main.town_center["coins"] = 0
	for _i in range(16):
		main.drop_coin()
	_assert(main.get_town_tier() == 3, "S9: Town center upgraded to tier 3 (16 yeopjeon)")
	main.king_coins = 12
	main.king_x = fc_x
	main.fire_carts[fc_idx]["coins"] = 0
	for _i in range(8):
		main.drop_coin()
	_assert(int(main.fire_carts[fc_idx]["tier"]) == 2 and str(main.get_fire_cart_tier_cfg(2).get("label", "")) == "신기전", "S9: Fire cart upgraded to 신기전 at town tier 3 (8 yeopjeon)")

	# Watchtower Lv.2 (4 coins) + auto-arrow at night
	main.king_coins = 6
	main.king_x = -270.0
	main.towers[0]["tier"] = 1
	main.towers[0]["coins"] = 0
	main.towers[0]["attack_timer"] = 0.0
	for _i in range(4):
		main.drop_coin()
	_assert(int(main.towers[0]["tier"]) == 2, "S9: Watchtower upgraded to Lv.2 (4 yeopjeon)")
	main.dropped_coins.clear()
	main.dokkaebis.clear()
	main.phase = main.Phase.NIGHT
	main.wave_spawn_queue = 0
	main.dokkaebis.append({"side": -1, "x": -270.0 - 200.0, "hp": 5.0, "max_hp": 5.0, "attack_timer": 1.0})
	main.step_simulation(0.1)
	_assert(float(main.dokkaebis[0]["hp"]) < 5.0, "S9: Watchtower shoots arrows at night")
	main.dokkaebis.clear()
	main.phase = main.Phase.DAY

	# Seasons & winter effects
	_assert(not main.is_winter(12) and main.is_winter(13), "S9: Winter starts on day 13")
	main.day = 13
	_assert(main.get_hunt_reward(1) == 0 and main.get_hunt_reward(3) == 1, "S9: Winter halves hunting income (rabbit 0, deer 1)")
	_assert(is_equal_approx(main.get_farm_interval(), 54.0), "S9: Winter lengthens farm interval (36s -> 54s)")
	_assert(main.get_wildlife_respawn_interval() > 30.0, "S9: Winter slows wildlife respawn (x1.5)")

	# Economy: decay after day 3 + upkeep from day 3
	main.day = 3
	_assert(is_equal_approx(main.get_wildlife_respawn_interval(), 18.0) and is_equal_approx(main.get_farm_interval(), 20.0), "S9: Day 3 base income intervals unchanged (18s/20s)")
	main.day = 5
	_assert(is_equal_approx(main.get_wildlife_respawn_interval(), 26.0) and is_equal_approx(main.get_farm_interval(), 28.0), "S9: Day 5 hunting/farm intervals decay (+4s per day after day 3)")
	main.day = 12
	_assert(is_equal_approx(main.get_wildlife_respawn_interval(), 30.0) and is_equal_approx(main.get_farm_interval(), 36.0), "S9: Day 12 harvest decay caps at 30s/36s")
	main.units.clear()
	main._spawn_unit(main.Job.ARCHER, 0.0)
	main._spawn_unit(main.Job.OFFICER, 0.0)
	main.day = 2
	_assert(main.get_daily_upkeep() == 0, "S9: No upkeep before day 3")
	main.day = 3
	_assert(main.get_daily_upkeep() == 5, "S9: Day 3 upkeep = archer 1 + officer 2 + general 2 = 5")
	main.king_coins = 10
	main.vault_coins = 0
	main.rest_day_today = false
	var paid: int = main._apply_daily_upkeep()
	_assert(paid == 5 and main.king_coins == 5, "S9: Day 3 upkeep deducted 5 yeopjeon from pouch")
	main.day = 4
	main.king_coins = 0
	main.vault_coins = 6
	paid = main._apply_daily_upkeep()
	_assert(paid == 3 and main.vault_coins == 3, "S9: Upkeep spills to vault and keeps 3-yeopjeon reserve")
	main.day = 3
	main.king_coins = 4
	main.vault_coins = 0
	paid = main._apply_daily_upkeep()
	_assert(paid == 1 and main.king_coins == 3, "S9: Upkeep reserves at least 3 yeopjeon (anticipates 0-stall)")

	# =========================================================
	# [Sprint 10] Enemy variants, Blood Moon, Victory/Defeat/Restart, real Save/Load
	# =========================================================
	main._init_world()
	main.game_started = true
	main.day = 2
	main.dokkaebis.clear()
	main._spawn_dokkaebi(1, "normal")
	main._spawn_dokkaebi(-1, "swift")
	main._spawn_dokkaebi(1, "brute")
	var e_normal: Dictionary = main.dokkaebis[0]
	var e_swift: Dictionary = main.dokkaebis[1]
	var e_brute: Dictionary = main.dokkaebis[2]
	_assert(str(e_swift["variant"]) == "swift" and float(e_swift["speed_mult"]) > 1.5 and float(e_swift["hp"]) < float(e_normal["hp"]), "S10: Swift 잡귀 is faster and lower HP than normal")
	_assert(str(e_brute["variant"]) == "brute" and float(e_brute["hp"]) > float(e_normal["hp"]) * 2.5 and float(e_brute["speed_mult"]) < 0.7, "S10: Brute 거대 도깨비 has 2.6x HP and slower speed")
	_assert(float(e_brute["wall_damage_mult"]) >= 2.0 and float(e_brute["damage_mult"]) > 1.0, "S10: Brute deals double damage to walls")
	# Brute wall hit: 6 * 1.5 * 2.0 = 18 damage
	main.dokkaebis.clear()
	main.walls[0]["tier"] = 2
	main.walls[0]["max_hp"] = 70.0
	main.walls[0]["hp"] = 70.0
	main._spawn_dokkaebi(-1, "brute")
	main.dokkaebis[0]["x"] = -340.0
	main.dokkaebis[0]["attack_timer"] = 0.0
	main.step_simulation(0.1)
	_assert(float(main.walls[0]["hp"]) <= 52.01, "S10: Brute hits wall for 18 damage (70 -> 52)")
	main.dokkaebis.clear()
	# Spawn pools by day
	var seen: Dictionary = {}
	for _i in range(80):
		seen[main.pick_dokkaebi_variant()] = true
	_assert(seen.has("swift") and not seen.has("brute"), "S10: Day 2 spawn pool includes swift but not brute")
	main.day = 4
	seen.clear()
	for _i in range(80):
		seen[main.pick_dokkaebi_variant()] = true
	_assert(seen.has("brute") and seen.has("swift") and seen.has("normal"), "S10: Day 4 spawn pool includes brute")

	# --- Blood Moon ---
	_assert(main.is_blood_moon_night(5) and main.is_blood_moon_night(10) and not main.is_blood_moon_night(4), "S10: Blood Moon every 5th day (5, 10, ...)")
	_assert(main.get_night_wave_count(5) == 15 and main.get_wave_count_for_day(5) == 10, "S10: Blood Moon night wave = ceil(10*1.5) = 15")
	_assert(main.is_rest_day(6) == true and main.is_rest_day(5) == false, "S10: Day after Blood Moon is a rest day")
	_assert(main.get_night_wave_count(6) == 10, "S10: Rest day night wave = 12 - 2 = 10")
	main.day = 5
	main.king_coins = 5
	main.vault_coins = 0
	main.king_jades = 0
	main.dropped_coins.clear()
	main.dokkaebis.clear()
	main._enter_night()
	_assert(main.wave_spawn_queue == 15 and main.is_blood_moon_night(), "S10: _enter_night on day 5 queues Blood Moon wave of 15")
	main.night_dokkaebi_defeated = 12
	main.night_dokkaebi_spawned = 15
	main.dokkaebis.clear()
	main._enter_dawn_summary()
	_assert("붉은 달" in main.last_dawn_summary and main.king_coins == 8, "S10: Blood Moon dawn grants +3 bonus yeopjeon")
	main._enter_day()
	_assert(main.day == 6 and main.rest_day_today == true, "S10: Day 6 is flagged as rest day")
	_assert(is_equal_approx(main.phase_timer, main.day_duration + 20.0), "S10: Rest day daytime lasts +20s longer")

	# --- Victory / Restart ---
	main._init_world()
	main.game_started = true
	main.day = 3
	_assert(main.is_victory == false and main.portals[0]["destroyed"] == false and main.portals[1]["destroyed"] == false, "S10: Fresh world has both portals intact")
	main.damage_portal(0, 999.0)
	_assert(main.portals[0]["destroyed"] == true and main.is_victory == false, "S10: Destroying one portal does not end the region")
	main.damage_portal(1, 999.0)
	_assert(main.portals[1]["destroyed"] == true and main.is_victory == true, "S10: Destroying both portals triggers victory")
	var day_at_victory: int = main.day
	main.king_x = -900.0
	main.step_simulation(0.5)
	_assert(is_equal_approx(main.king_x, -900.0) and main.day == day_at_victory, "S10: Simulation freezes after victory")
	main.restart_game()
	_assert(main.is_victory == false and main.day == 1 and main.king_coins == 8 and main.get_town_tier() == 1, "S10: Restart resets victory, day, coins, town center")
	_assert(main.portals[0]["destroyed"] == false and main.portals[1]["destroyed"] == false and main.is_game_over == false, "S10: Restart rebuilds portals and clears game over")
	_assert(main.count_units(main.Job.VAGRANT) == 3 and main.count_units(main.Job.ARCHER) == 1, "S10: Restart restores starter units")

	# --- Defeat / Restart ---
	main.has_protection_talisman = false
	main.king_coins = 0
	main.has_royal_seal = true
	main.royal_seal_dropped = false
	main.king_invuln = 0.0
	main.damage_king()
	_assert(main.royal_seal_dropped == true and main.is_game_over == false, "S10: First hit at 0 coins drops royal seal")
	main.king_invuln = 0.0
	main.damage_king()
	_assert(main.is_game_over == true and main.game_over_reason != "", "S10: Second hit triggers defeat state")
	main.restart_game()
	_assert(main.is_game_over == false and main.has_royal_seal == true and main.king_coins == 8, "S10: Restart after defeat clears defeat state")

	# --- Real Save / Load (user://save.json) ---
	main.restart_game()
	main.day = 4
	main.king_coins = 13
	main.vault_coins = 5
	main.king_jades = 2
	main.pouch_tier = 1
	main.pouch_capacity = 30
	main.king_max_coins = 30
	main.town_center["tier"] = 2
	main.walls[0]["tier"] = 2
	main.walls[0]["max_hp"] = 70.0
	main.walls[0]["hp"] = 45.0
	main.farm_plots[0]["built"] = true
	main.hidden_tree["opened"] = true
	main.king_x = 123.0
	main.haetae_unlocked = true
	main._apply_mount_stats("haetae")
	main._spawn_unit(main.Job.FARMER, 50.0)
	main.damage_portal(1, 25.0)
	main._autosave("s10_test_save")
	_assert(main.has_save() == true, "S10: _autosave writes user://save.json (has_save true)")
	var save_raw := FileAccess.get_file_as_string("user://save.json")
	var save_parsed: Variant = JSON.parse_string(save_raw)
	_assert(save_parsed is Dictionary and int((save_parsed as Dictionary).get("day", 0)) == 4, "S10: save.json is valid JSON with serialized day")
	# mutate then load
	main.day = 9
	main.king_coins = 0
	main.vault_coins = 0
	main.town_center["tier"] = 1
	main.walls[0]["tier"] = 0
	main.farm_plots[0]["built"] = false
	main.hidden_tree["opened"] = false
	main.king_x = -500.0
	main.current_mount = "horse"
	main.haetae_unlocked = false
	main.units.clear()
	main.portals[1]["hp"] = 60.0
	main.portals[1]["destroyed"] = false
	main.pouch_tier = 0
	main.pouch_capacity = 20
	_assert(main.load_game() == true, "S10: load_game restores from save.json")
	_assert(main.day == 4 and main.king_coins == 13 and main.vault_coins == 5 and main.king_jades == 2, "S10: Load restores day, coins, vault, jades")
	_assert(main.pouch_tier == 1 and main.pouch_capacity == 30 and main.king_max_coins == 30, "S10: Load restores pouch upgrade")
	_assert(main.get_town_tier() == 2 and int(main.walls[0]["tier"]) == 2 and is_equal_approx(float(main.walls[0]["hp"]), 45.0), "S10: Load restores town center & wall state")
	_assert(main.farm_plots[0]["built"] == true and main.hidden_tree["opened"] == true, "S10: Load restores farm & hidden tree")
	_assert(is_equal_approx(main.king_x, 123.0) and main.current_mount == "haetae" and main.haetae_unlocked == true, "S10: Load restores position & mount")
	_assert(main.count_units(main.Job.FARMER) == 1, "S10: Load restores units")
	_assert(main.portals[1]["destroyed"] == false and is_equal_approx(float(main.portals[1]["hp"]), 35.0), "S10: Load restores portal damage (60 -> 35)")

	# =========================================================
	# [Sprint 11] Tutorial badge, procedural SFX & day/night BGM, mute/volume, FX, upkeep floor (seq 67)
	# =========================================================
	main.restart_game()
	main.tutorial_step = 0
	_assert(main.get_tutorial_hint().contains("힌트 1/4") and main.get_tutorial_hint().contains("이동"), "S11: Tutorial step 1 hint badge (move) shown")
	main.step_simulation(0.1)
	_assert(main.tutorial_step == 0, "S11: Tutorial holds at step 1 until prince moves")
	main.has_moved_once = true
	main.step_simulation(0.1)
	_assert(main.tutorial_step == 1, "S11: Tutorial advances to step 2 after moving")
	main.has_dropped_once = true
	main.step_simulation(0.1)
	_assert(main.tutorial_step == 2 and main.get_tutorial_hint().contains("성벽"), "S11: Tutorial advances to step 3 (defense) after first drop")
	main.walls[0]["tier"] = 1
	main.walls[0]["max_hp"] = 30.0
	main.walls[0]["hp"] = 30.0
	main._spawn_unit(main.Job.ARCHER, 0.0)
	main.step_simulation(0.1)
	_assert(main.tutorial_step == 3 and main.get_tutorial_hint().contains("귀문"), "S11: Tutorial advances to step 4 (portal) after wall + 2 archers")
	main._spawn_unit(main.Job.OFFICER, 0.0)
	main.squad_order_active = true
	main.squad_target_portal_idx = 0
	main.step_simulation(0.1)
	_assert(main.tutorial_step == 4 and main.get_tutorial_hint() == "", "S11: Tutorial completes after officer squad order")

	# --- Procedural audio: SFX + day/night BGM ---
	main.audio_unlocked = false
	main.unlock_audio()
	_assert(main.audio_unlocked == true and main.audio_built == true and main.sfx_streams.size() >= 9, "S11: First-touch unlock_audio builds 9 SFX + BGM streams")
	var coin_wav: AudioStreamWAV = main.sfx_streams["coin"]
	_assert(coin_wav != null and coin_wav.format == AudioStreamWAV.FORMAT_16_BITS and coin_wav.mix_rate == 16000 and coin_wav.data.size() > 1000, "S11: Coin SFX is valid 16-bit 16kHz PCM WAV")
	var has_all_sfx := true
	for sname in ["coin", "build", "bow", "cannon", "hit", "gong_night", "gong_dawn", "win", "lose"]:
		if not main.sfx_streams.has(sname) or (main.sfx_streams[sname] as AudioStreamWAV).data.size() < 500:
			has_all_sfx = false
	_assert(has_all_sfx, "S11: All 9 SFX buffers generated (coin/build/bow/cannon/hit/gongs/win/lose)")
	var day_len: float = float(main.bgm_day_stream.data.size()) / 2.0 / 16000.0
	var night_len: float = float(main.bgm_night_stream.data.size()) / 2.0 / 16000.0
	_assert(main.bgm_day_stream.loop_mode == AudioStreamWAV.LOOP_FORWARD and day_len > 10.0, "S11: Day BGM seamless loop generated (%.1fs)" % day_len)
	_assert(main.bgm_night_stream.loop_mode == AudioStreamWAV.LOOP_FORWARD and night_len > 14.0, "S11: Night BGM seamless loop generated (%.1fs)" % night_len)
	_assert(main.bgm_night_stream.data != main.bgm_day_stream.data, "S11: Day and Night BGM are distinct streams")

	# --- Mute & volume controls ---
	main.sfx_muted = false
	main.volume_step = 2
	_assert(is_equal_approx(main.get_volume_linear(), 0.7) and main.get_volume_label() == "중간", "S11: Volume step 2 = 중간 (0.7 linear)")
	_assert(main.toggle_mute() == true and main.get_volume_linear() == 0.0, "S11: Mute toggle sets volume to 0")
	main.toggle_mute()
	_assert(main.get_volume_linear() > 0.0, "S11: Unmute restores volume")
	main.volume_step = 2
	_assert(main.cycle_volume() == 3 and main.get_volume_linear() == 1.0, "S11: Volume button cycles to 높음 (1.0)")
	main.volume_step = 0
	_assert(main.get_volume_linear() == 0.0 and main.get_volume_label() == "끔", "S11: Volume step 0 = 끔")
	main.volume_step = 2

	# --- Hit flash / shake / particles ---
	main.hit_flash_timer = 0.0
	main.shake_timer = 0.0
	main.king_invuln = 0.0
	main.has_protection_talisman = false
	main.king_coins = 5
	main.damage_king()
	_assert(main.hit_flash_timer > 0.0 and main.shake_timer > 0.0, "S11: King hit triggers screen flash & shake timers")
	var pc_before: int = main.particles.size()
	main.king_coins = 5
	main.drop_coin()
	_assert(main.particles.size() > pc_before, "S11: Dropping yeopjeon spawns spark particles")

	# --- seq 67: upkeep reserve floor works in actual game code (day 7-8) ---
	main.restart_game()
	main.day = 7
	main.rest_day_today = false
	_assert(main.get_daily_upkeep() == 6, "S11: Day 7 upkeep with starter squad = ceil(4 x 1.32) = 6")
	main.day = 8
	_assert(main.get_daily_upkeep() == 6, "S11: Day 8 upkeep = ceil(4 x 1.40) = 6")
	main.king_coins = 5
	main.vault_coins = 0
	var paid8: int = main._apply_daily_upkeep()
	_assert(paid8 == 2 and main.king_coins == 3, "S11: Upkeep floor keeps 3 yeopjeon on day 8 (5 coins, due 6 -> pay 2)")
	main.king_coins = 2
	main.vault_coins = 0
	paid8 = main._apply_daily_upkeep()
	_assert(paid8 == 0 and main.king_coins == 2, "S11: With <=3 yeopjeon upkeep takes nothing (never drains to 0)")
	main.king_coins = 0
	main.vault_coins = 10
	paid8 = main._apply_daily_upkeep()
	_assert(paid8 == 6 and main.vault_coins == 4, "S11: Vault pays upkeep while keeping the 3-coin floor")

	# =========================================================
	# [Sprint 12] Region 2 (한양 관문), 화포장, 청룡, 성황당, 저잦거리 주사위
	# =========================================================
	main.restart_game()
	_assert(str(main._get_region().get("name", "")) == "강화도(초지진)" and main.region_idx == 0, "S12: Default region is 강화도(초지진) (region 0)")
	_assert(is_equal_approx(float(main.portals[0]["max_hp"]), 60.0), "S12: Region 1 portal HP = 60")
	# Sprint 13: 판옥선 수리 (4+4+4=12엽전) → 귀문 봉인 → 출항
	main.king_coins = 20
	main.king_x = float(main.shipyard["x"])
	for _i in range(12):
		main.drop_coin()
	_assert(main.is_ship_repaired() == true and main.king_coins == 8, "S12: Ship repaired at shipyard (12 yeopjeon) before sailing (Sprint 13)")
	main.damage_portal(0, 999.0)
	main.damage_portal(1, 999.0)
	_assert(main.is_victory == true, "S12: Clearing region 1 triggers victory")
	main.start_next_region()
	_assert(main.region_idx == 1 and str(main._get_region().get("name", "")) == "한산도", "S12: Next-region button sails to 한산도")
	_assert(is_equal_approx(float(main.portals[0]["max_hp"]), 90.0) and main.is_victory == false and main.day == 1, "S12: Region 2 starts day 1 with portal HP 90")
	main.dropped_coins.clear()
	main.dokkaebis.clear()
	main.day = 1
	main._spawn_dokkaebi(1, "normal")
	_assert(is_equal_approx(float(main.dokkaebis[0]["max_hp"]), 3.0 * 1.35), "S12: Region 2 dokkaebi HP x1.35 (3 -> 4.05)")
	_assert(main.get_night_wave_count(1) == 3, "S12: Region 2 wave x1.15 (ceil 2*1.15 = 3)")
	main.dokkaebis.clear()

	# --- 화포장 (Fire Master) ---
	main.restart_game()
	main.king_coins = 20
	main.town_center["tier"] = 1
	_assert(main.can_recruit_fire_master() == false, "S12: Fire Master locked before town tier 2")
	main.town_center["tier"] = 2
	_assert(main.recruit_fire_master() == true and bool(main.fire_master["unlocked"]) == true and main.king_coins == 12, "S12: Fire Master recruited at town tier 2 (8 yeopjeon)")
	main.dropped_coins.clear()
	main.dokkaebis.clear()
	main.phase = main.Phase.NIGHT
	main.wave_spawn_queue = 0
	main.fire_master["x"] = 0.0
	main.fire_master["attack_timer"] = 0.0
	main.dokkaebis.append({"side": 1, "x": 200.0, "hp": 5.0, "max_hp": 5.0, "attack_timer": 1.0})
	main.step_simulation(0.1)
	_assert(main.dokkaebis.size() == 1 and float(main.dokkaebis[0]["hp"]) < 5.0, "S12: Fire Master bombards dokkaebi within range at night")
	main.dokkaebis.clear()
	main.phase = main.Phase.DAY

	# --- 청룡 (Cheongryong mount) — Sprint 13: 연못 발견 + 봉헌 + 본진 2단계 ---
	main.restart_game()
	main.king_coins = 20
	main.town_center["tier"] = 1
	_assert(main.switch_mount("cheongryong") == false and main.cheongryong_unlocked == false, "S12: Cheongryong blocked before discovery/town tier 2")
	main.king_x = float(main._get_mount_site_runtime("cheongryong")["x"])
	main.step_simulation(0.1)
	_assert(main.cheongryong_discovered == true, "S12: Cheongryong pond discovered by approaching (Sprint 13)")
	for _i in range(8):
		main.drop_coin()
	_assert(main.cheongryong_unlocked == false and main.king_coins == 20, "S12: Cheongryong blocked before town tier 2 (coins refunded)")
	main.town_center["tier"] = 2
	for _i in range(8):
		main.drop_coin()
	_assert(main.cheongryong_unlocked == true and main.king_coins == 12, "S12: Cheongryong unlocked at town tier 2 (8 yeopjeon)")
	_assert(main.switch_mount("cheongryong") == true, "S12: Switched to Cheongryong after unlock")
	_assert(is_equal_approx(main.king_speed, 350.0) and is_equal_approx(main.mount_max_stamina, 160.0), "S12: Cheongryong speed 350 / stamina 160")
	main.king_x = 0.0
	main.dokkaebis.append({"side": 1, "x": 120.0, "hp": 10.0, "max_hp": 10.0, "attack_timer": 1.0})
	main.mount_stamina = 160.0
	var sp_cr: Dictionary = main.use_mount_special()
	_assert(sp_cr["ok"] == true and str(sp_cr.get("special", "")) == "천둥 포효" and float(main.dokkaebis[0]["hp"]) <= 6.0, "S12: Cheongryong special 천둥 포효 deals 4 AoE damage")
	main.dokkaebis.clear()

	# --- 오래된 성황당 (Hidden Shrine) ---
	main.restart_game()
	main.king_coins = 10
	main.king_x = float(main.hidden_shrine["x"])
	main.dropped_coins.clear()
	_assert(is_equal_approx(float(main.hidden_shrine["x"]), 920.0) and int(main.hidden_shrine["cost"]) == 5, "S12: Hidden shrine at x=920 with cost 5")
	for _i in range(5):
		main.drop_coin()
	_assert(main.hidden_shrine["opened"] == true and main.shrine_blessing == true and main.morale_timer > 0.0, "S12: Shrine opens after 5 yeopjeon (blessing + morale)")
	_assert(is_equal_approx(main.get_unit_damage_mult(), 1.1), "S12: Shrine blessing gives permanent +10% damage")
	_assert(is_equal_approx(main.get_unit_cooldown_mult(), 0.9 * 0.7), "S12: Morale gives extra attack speed (0.9 x 0.7)")
	main.morale_timer = 0.0
	_assert(is_equal_approx(main.get_unit_cooldown_mult(), 0.9), "S12: After morale ends, permanent cooldown x0.9 remains")

	# --- 저잦거리 주사위 (Dice Board gamble) ---
	main.restart_game()
	var dev: float = main.get_dice_expected_value()
	var dcost: int = int(main.dice_board["cost"])
	print("INFO: DiceBoard cost=%d, EV=%.2f (return=%.1f%%)" % [dcost, dev, (dev / float(dcost)) * 100.0])
	_assert(dcost == 2 and dev <= 2.0 and dev >= 1.6, "S12: Dice EV neutral-to-slightly-negative (%.2f, %.1f%%)" % [dev, (dev / float(dcost)) * 100.0])
	_assert(bool(main.balance.get_value("dice_board", "in_game_coins_only", false)) == true, "S12: Dice board uses in-game coins only")
	main.king_coins = 20
	main.vault_coins = 0
	main.dice_board["rolls_today"] = 0
	main.dice_board["cooldown_left"] = 0.0
	var dr1: Dictionary = main.roll_dice("dud")
	_assert(dr1["ok"] == true and int(dr1.get("payout", -1)) == 0 and main.king_coins == 18, "S12: Dice roll costs 2 yeopjeon; dud pays 0")
	_assert(main.can_roll_dice() == false, "S12: Dice cooldown blocks immediate re-roll")
	main.dice_board["cooldown_left"] = 0.0
	var dr2: Dictionary = main.roll_dice("jackpot")
	_assert(dr2["ok"] == true and int(dr2.get("payout", 0)) == 5 and main.king_coins == 20 and main.vault_coins == 1, "S12: Dice jackpot pays +5 yeopjeon (overflow to vault at pouch cap)")
	for _i in range(3):
		main.dice_board["cooldown_left"] = 0.0
		main.roll_dice("one")
	main.dice_board["cooldown_left"] = 0.0
	var dr6: Dictionary = main.roll_dice("two")
	_assert(dr6["ok"] == false, "S12: Dice daily limit (5) blocks 6th roll")
	# Context action button picks peddler / dice near their spots
	main.king_x = float(main.peddler["x"])
	_assert(str(main._get_context_action().get("id", "")) == "peddler", "S12: Context button offers peddler bundle near peddler")
	main.king_x = float(main.dice_board["x"])
	_assert(str(main._get_context_action().get("id", "")) == "dice", "S12: Context button offers dice roll near dice board")

	# =========================================================
	# [Sprint 13] 대개편: 잔잔한 BGM 크로스페이드 · 광활한 맵·탈것 발견 · 물/비/파문 ·
	#   조선소/배 수리 · 섬 월드맵 · 밤 횃불 · 보부상 근접 안내 · 구버전 세이브 호환
	# =========================================================
	# --- 1. BGM 크로스페이드 + 음량/음소거 연동 ---
	main.restart_game()
	_assert(main.bgm_players.size() == 2, "S13: Two BGM AudioStreamPlayers exist for crossfade")
	var fade_sec: float = float(main.balance.get_value("audio", "bgm_crossfade_sec", 0.0))
	_assert(fade_sec >= 2.5 and fade_sec <= 4.0, "S13: BGM crossfade duration in 2.5~4s (%.1fs)" % fade_sec)
	main.sfx_muted = false
	main.volume_step = 2
	main.phase = main.Phase.DAY
	main._update_bgm_for_phase()
	_assert(main.bgm_current == "day" and main.get_bgm_gain(main.bgm_active) == 1.0 and not main.bgm_fading, "S13: Day BGM active at full gain")
	main.phase = main.Phase.DUSK_WARNING
	main.phase_timer = 5.0
	main._update_bgm_for_phase()
	_assert(main.bgm_current == "night" and main.bgm_fading == true and main.bgm_fade_t == 0.0, "S13: Dusk/night switch starts crossfade (fade_t=0)")
	var old_idx: int = 1 - main.bgm_active
	var new_idx: int = main.bgm_active
	main._step_bgm_crossfade(fade_sec * 0.5)
	var g_new_half: float = main.get_bgm_gain(new_idx)
	var g_old_half: float = main.get_bgm_gain(old_idx)
	_assert(g_new_half > 0.3 and g_old_half > 0.3 and is_equal_approx(g_new_half + g_old_half, 1.0), "S13: Mid-crossfade both streams audible, gains sum to 1 (%.2f/%.2f)" % [g_new_half, g_old_half])
	main.toggle_mute()
	_assert(main.bgm_players[new_idx].volume_db <= -70.0 and main.bgm_players[old_idx].volume_db <= -70.0, "S13: Mute silences both BGM players during crossfade")
	main.toggle_mute()
	main._step_bgm_crossfade(fade_sec * 0.6)
	_assert(main.bgm_fading == false and main.get_bgm_gain(new_idx) == 1.0 and main.get_bgm_gain(old_idx) == 0.0, "S13: Crossfade completes — new stream full, old silent")
	_assert(main.bgm_players[new_idx].volume_db > -40.0, "S13: Unmuted BGM volume restored after unmute & fade")
	main.phase = main.Phase.DAY
	main._update_bgm_for_phase()
	_assert(main.bgm_current == "day" and main.bgm_fading == true, "S13: Night -> Day also crossfades without cutting")
	main._step_bgm_crossfade(fade_sec + 0.1)
	_assert(main.bgm_fading == false and main.bgm_current == "day", "S13: Day crossfade finishes cleanly")

	# --- 2. 광활한 맵 + 탐험 랜드마크 + 탈것 발견 경험 ---
	main.restart_game()
	var world_w: float = main.world_max_x - main.world_min_x
	_assert(world_w >= 4800.0 and world_w >= 2400.0 * 2.0, "S13: World width widened to %.0fpx (>=2x original 2400)" % world_w)
	_assert(main.world_min_x <= -3000.0 and main.world_max_x >= 3000.0, "S13: Exploration zones extend past ±3000")
	_assert(main.landmarks.size() == 4 and float(main._get_landmark("ruins")["x"]) < -1500.0 and float(main._get_landmark("beacon")["x"]) > 2000.0, "S13: 4 distant landmarks placed (폐허·약수터·봉화대·등대)")
	_assert(float(main._get_mount_site_runtime("haetae")["x"]) < -2000.0 and float(main._get_mount_site_runtime("cheongryong")["x"]) > 1500.0, "S13: Mount discovery sites far left/right (해태 -2450 / 청룡 1900)")
	_assert(main.signposts.size() == 2 and absf(float(main.signposts[0]["x"])) > 1400.0, "S13: Signposts placed mid-way for quick night return")
	_assert(main.get_exploration_summary_text().contains("배 수리"), "S13: Exploration HUD summary shows ship/mount progress")
	main.king_coins = 20
	_assert(main.switch_mount("haetae") == false and main.haetae_discovered == false, "S13: Haetae cannot be switched before discovery")
	main.king_x = float(main._get_mount_site_runtime("haetae")["x"])
	main.step_simulation(0.1)
	_assert(main.haetae_discovered == true and main.haetae_unlocked == false, "S13: Approaching 해태 석상 제단 discovers it")
	_assert(main.get_mount_site_guide_text("haetae").contains("해금"), "S13: Mount site guide explains unlock after discovery")
	for _i in range(4):
		main.drop_coin()
	_assert(main.haetae_unlocked == true and main.king_coins == 16, "S13: Haetae unlocked at altar with 4 yeopjeon")
	_assert(main.switch_mount("haetae") == true and main.current_mount == "haetae", "S13: Unlocked haetae can be switched")
	main.king_x = main.mount_stable_x
	_assert(str(main._get_context_action().get("id", "")) == "mount" and str(main._get_context_action().get("label", "")).contains("기본 말"), "S13: Stable context button cycles only unlocked mounts")
	main._do_context_action()
	_assert(main.current_mount == "horse", "S13: Context mount button switched back to horse")
	main.king_x = -500.0
	main.move_input_override = 1.0
	for _i in range(15):
		main.step_simulation(0.1)
	var x_a: float = main.king_x
	main.step_simulation(0.1)
	var gallop_dx: float = main.king_x - x_a
	main.move_input_override = 0.0
	_assert(gallop_dx > main.king_speed * 0.1 * 1.1, "S13: Gallop bonus raises sustained speed (%.1f > %.1f)" % [gallop_dx, main.king_speed * 0.11])
	main.king_x = float(main.signposts[1]["x"])
	_assert(str(main._get_context_action().get("id", "")) == "signpost", "S13: Signpost offers fast-return context action")
	_assert(main.use_signpost_return() == true and absf(main.king_x) < 1.0 and main.signpost_cooldown > 0.0, "S13: Signpost returns king to town center with cooldown")
	_assert(main.use_signpost_return() == false, "S13: Signpost return blocked during cooldown")

	# --- 3. 물 · 수면 반사 · 비 · 파문 ---
	main.restart_game()
	_assert(main.water_y > main.ground_y and main.water_y < 720.0, "S13: Foreground water band below ground (water_y=%.0f)" % main.water_y)
	var srcs: Array = main.get_water_reflection_sources()
	var kinds: Array = []
	for s in srcs:
		kinds.append(str(s["kind"]))
	_assert(kinds.has("sky") and kinds.has("prince") and kinds.has("town") and kinds.has("ship"), "S13: Water reflections include sky/prince/town/ship")
	_assert(not kinds.has("torch"), "S13: Torch reflections only appear at night/dusk")
	main.force_weather("rain")
	_assert(main.is_raining() == true and main.rain_intensity >= 1.0, "S13: force_weather('rain') starts rain")
	for _i in range(12):
		main.step_simulation(0.1)
	_assert(main.water_ripples.size() > 0, "S13: Rain spawns concentric water ripples (%d)" % main.water_ripples.size())
	main.water_ripples.clear()
	main.spawn_water_ripple(0.0, 50.0, 1.0)
	var rip_r0: float = main.get_ripple_radius(main.water_ripples[0])
	main.update_weather_water(0.25)
	var rip_r1: float = main.get_ripple_radius(main.water_ripples[0])
	_assert(rip_r1 > rip_r0, "S13: Ripple radius expands over time (%.1f -> %.1f)" % [rip_r0, rip_r1])
	_assert(main.water_ripples.size() <= int(main.balance.get_value("weather", "rain_max_ripples", 22)) + 1, "S13: Ripple count is capped")
	main.force_weather("clear")
	for _i in range(50):
		main.step_simulation(0.1)
	_assert(main.is_raining() == false and main.rain_intensity <= 0.01 and main.water_ripples.size() == 0, "S13: Rain stops and ripples fade out")

	# --- 4. 조선소 & 판옥선 3단계 수리 (4+4+4=12엽전) ---
	main.restart_game()
	main.king_coins = 20
	_assert(is_equal_approx(float(main.shipyard["x"]), 1350.0) and (main.shipyard["stages"] as Array).size() == 3, "S13: Shipyard at x=1350 with 3 repair stages")
	_assert(is_equal_approx(float(main.shipyard["stages"][0]["cost"]), 4.0) and is_equal_approx(float(main.shipyard["stages"][1]["cost"]), 4.0) and is_equal_approx(float(main.shipyard["stages"][2]["cost"]), 4.0) and int(main.balance.get_value("shipyard", "total_cost", 0)) == 12, "S13: Ship repair 4+4+4 = 12 yeopjeon")
	_assert(main.is_ship_repaired() == false, "S13: Ship starts unrepaired")
	main.king_x = float(main.shipyard["x"])
	_assert(main.get_nearby_guide_text().contains("조선소") and main.get_nearby_guide_text().contains("선체"), "S13: Shipyard guide explains stage & how to pay")
	for _i in range(4):
		main.drop_coin()
	_assert(int(main.shipyard["stage"]) == 1 and int(main.shipyard["coins"]) == 0, "S13: 4 yeopjeon completes stage 1 (선체)")
	for _i in range(4):
		main.drop_coin()
	_assert(int(main.shipyard["stage"]) == 2 and main.is_ship_repaired() == false, "S13: 4 more completes stage 2 (돛)")
	for _i in range(4):
		main.drop_coin()
	_assert(int(main.shipyard["stage"]) == 3 and main.is_ship_repaired() == true and main.king_coins == 8, "S13: Total 12 yeopjeon completes all 3 stages (ship repaired)")
	_assert(main.get_nearby_guide_text().contains("수리 완료"), "S13: Shipyard guide updates to repaired state")

	# --- 5. 섬 지역명 & 월드맵 (해금/미해금/현재 위치/출항) ---
	_assert(main.get_region_count() == 4, "S13: 4 islands defined (강화도·한산도·제주도·울릉도)")
	var r_names: Array = []
	for ri in range(main.get_region_count()):
		r_names.append(str(main.balance.data["regions"][ri]["name"]))
	_assert(r_names[0] == "강화도(초지진)" and r_names[1] == "한산도" and r_names[2] == "제주도" and r_names[3] == "울릉도", "S13: Island-form region names")
	_assert(main.get_island_status(0) == "current" and main.get_island_status(1) == "locked" and main.is_island_unlocked(1) == false, "S13: Island 2 locked before island 1 clear; island 1 is current")
	_assert(main.can_sail_to(1) == false, "S13: Cannot sail to locked island")
	var wm_txt: String = main.get_world_map_summary_text()
	_assert(wm_txt.contains("강화도(초지진)") and wm_txt.contains("한산도") and wm_txt.contains("현재 위치") and wm_txt.contains("잠김"), "S13: World map summary shows current & locked islands")
	main.open_world_map()
	_assert(main.world_map_open == true, "S13: open_world_map toggles map state")
	main.close_world_map()
	_assert(main.world_map_open == false, "S13: close_world_map hides map")
	main.damage_portal(0, 999.0)
	_assert(main.is_island_unlocked(1) == false, "S13: One portal down does not unlock next island yet")
	main.damage_portal(1, 999.0)
	_assert(main.is_victory == true and main.cleared_regions.has(0), "S13: Clearing both portals marks island 1 cleared")
	_assert(main.is_island_unlocked(1) == true and main.get_island_status(1) == "available" and main.can_sail_to(1) == true, "S13: Island 2 unlocked & sailable with repaired ship + cleared island 1")
	_assert(main.can_sail_to(2) == false and main.get_island_status(2) == "locked", "S13: Island 3 still locked behind island 2 clear")
	main.king_x = -900.0
	main.step_simulation(0.5)
	_assert(is_equal_approx(main.king_x, -900.0), "S13: Simulation frozen on victory screen until continue")
	main.continue_after_victory()
	main.move_input_override = 1.0
	main.step_simulation(0.2)
	main.move_input_override = 0.0
	_assert(main.king_x > -900.0, "S13: continue_after_victory lets player keep exploring/repairing")
	_assert(main.sail_to_region(1) == true, "S13: sail_to_region(1) succeeds via world map")
	_assert(main.region_idx == 1 and str(main._get_region().get("name", "")) == "한산도", "S13: Arrived at 한산도")
	_assert(main.is_ship_repaired() == true and main.cleared_regions.has(0) and main.is_victory == false, "S13: Voyage progress kept after sailing (ship repaired, cleared islands)")
	_assert(is_equal_approx(main.water_y, main.ground_y + 88.0), "S13: Water band maintained on new island")
	main.restart_game()
	_assert(main.region_idx == 0 and main.is_ship_repaired() == false and main.cleared_regions.is_empty(), "S13: Restart resets island/voyage progress")

	# --- 6. 밤 연출 & 횃불 조명 (flicker + glow) ---
	main.phase = main.Phase.DAY
	main.phase_timer = 60.0
	_assert(main.are_torches_lit() == false and main.get_torch_light_level(0) == 0.0, "S13: Torches off during day")
	var torch_list: Array = main.get_torches()
	_assert(torch_list.size() >= 8, "S13: Torches placed at town/portals/shipyard/sites/signposts (%d)" % torch_list.size())
	main.phase = main.Phase.DUSK_WARNING
	main.phase_timer = 9.0
	_assert(main.are_torches_lit() == false, "S13: Torches still off in early dusk")
	main.phase_timer = 3.0
	_assert(main.are_torches_lit() == true, "S13: Torches lit in late dusk (<=6s)")
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	_assert(main.are_torches_lit() == true and main.get_torch_light_level(0) > 0.5, "S13: Torches lit at night with warm glow level")
	var lv_a: float = main.get_torch_flicker(0, 1.0)
	var lv_b: float = main.get_torch_flicker(0, 1.37)
	_assert(absf(lv_a - lv_b) > 0.01, "S13: Torch flame flickers over time (%.2f -> %.2f)" % [lv_a, lv_b])
	var lit_kinds: Array = []
	for s in main.get_water_reflection_sources():
		lit_kinds.append(str(s["kind"]))
	_assert(lit_kinds.has("torch"), "S13: Lit torches are reflected on the water at night")
	main.phase = main.Phase.DAY
	main.phase_timer = 60.0

	# --- 7. 보부상 발견 가능성 & 근접 안내 + 엽전 떨어뜨리기 결제 ---
	main.restart_game()
	main.king_coins = 12
	main.king_x = 0.0
	_assert(main.is_near_peddler() == false and main.get_peddler_guide_text() == "" and main.get_peddler_bubble_text() == "", "S13: Peddler guide hidden when far away")
	main.king_x = float(main.peddler["x"])
	_assert(main.is_near_peddler() == true, "S13: Approaching peddler shows guidance")
	var bubble: String = main.get_peddler_bubble_text()
	var guide: String = main.get_peddler_guide_text()
	_assert(bubble.contains("3엽전") and bubble.contains("떨어뜨리"), "S13: Peddler head bubble shows 3 yeopjeon & how to buy")
	_assert(guide.contains("무엇을") and guide.contains("얼마에") and guide.contains("어떻게") and guide.contains("남은 횟수 3/3"), "S13: Peddler guide panel states what/price/how/remaining today")
	_assert(guide.contains("2.45") and guide.contains("35%") and guide.contains("5%"), "S13: Peddler guide shows odds table & expected value (2.45)")
	_assert(guide.contains("엽전 떨어뜨리기") and guide.contains("보부상 봇짐"), "S13: Peddler guide mentions both drop-button and context-button methods")
	_assert(main.get_peddler_remaining_today() == 3 and main.get_peddler_odds_text().contains("꽝"), "S13: Peddler remaining count & odds text available")
	main.drop_coin()
	main.drop_coin()
	_assert(int(main.peddler["coins"]) == 2 and int(main.peddler["purchases_today"]) == 0, "S13: Dropped coins accumulate at peddler (2/3)")
	main.drop_coin()
	_assert(int(main.peddler["purchases_today"]) == 1 and int(main.peddler["coins"]) == 0 and float(main.peddler["cooldown_left"]) > 0.0, "S13: 3rd dropped coin completes peddler purchase & starts cooldown")
	_assert(main.get_peddler_remaining_today() == 2 and main.get_peddler_bubble_text().contains("잠시 후"), "S13: Bubble reflects cooldown & remaining count after purchase")
	var coins_pre: int = main.king_coins
	main.drop_coin()
	_assert(main.king_coins == coins_pre and int(main.peddler["purchases_today"]) == 1, "S13: Dropped coin during cooldown is refunded (no purchase)")

	# --- 8. 구버전(version 2) 세이브 호환 + 신규 필드 라운드트립 ---
	main.restart_game()
	main.day = 3
	main.king_coins = 11
	main.shipyard["stage"] = 2
	main.shipyard["coins"] = 1
	main.cleared_regions.append(0)
	main.haetae_discovered = true
	main.haetae_unlocked = true
	main.mount_stamina_bonus = 20
	main._get_landmark("ruins")["opened"] = true
	main.peddler["coins"] = 1
	main._autosave("s13_roundtrip")
	main.shipyard["stage"] = 0
	main.cleared_regions.clear()
	main.haetae_unlocked = false
	main.haetae_discovered = false
	main.mount_stamina_bonus = 0
	main._get_landmark("ruins")["opened"] = false
	main.peddler["coins"] = 0
	_assert(main.load_game() == true, "S13: load_game restores Sprint 13 save")
	_assert(int(main.shipyard["stage"]) == 2 and int(main.shipyard["coins"]) == 1, "S13: Load restores ship repair progress")
	_assert(main.cleared_regions.has(0) and main.haetae_unlocked == true and main.haetae_discovered == true and main.mount_stamina_bonus == 20, "S13: Load restores cleared islands, discovery & stamina bonus")
	_assert(main._is_landmark_opened("ruins") == true and int(main.peddler["coins"]) == 1, "S13: Load restores landmarks & peddler partial coins")
	_assert(main.get_mount_site_guide_text("haetae").contains("탑승 가능"), "S13: Loaded haetae state keeps mount available")
	var legacy: Dictionary = main._serialize_state()
	for k in ["shipyard", "landmarks", "cleared_regions", "is_victory", "post_victory_explore", "weather_today", "rain_timer", "signpost_cooldown", "mount_sites", "haetae_discovered", "cheongryong_discovered", "mount_stamina_bonus", "peddler"]:
		legacy.erase(k)
	legacy["version"] = 2
	legacy["day"] = 5
	legacy["king_coins"] = 7
	legacy["region_idx"] = 0
	legacy["haetae_unlocked"] = false
	legacy["cheongryong_unlocked"] = false
	legacy["current_mount"] = "horse"
	var lf := FileAccess.open("user://save.json", FileAccess.WRITE)
	lf.store_string(JSON.stringify(legacy))
	lf.close()
	_assert(main.load_game() == true, "S13: Legacy version-2 save (no Sprint 13 fields) loads")
	_assert(main.day == 5 and main.king_coins == 7, "S13: Legacy save restores core values")
	_assert(int(main.shipyard["stage"]) == 0 and main.is_ship_repaired() == false and main.cleared_regions.is_empty(), "S13: Legacy save defaults ship/cleared state safely")
	_assert(main.haetae_discovered == false and main.landmarks.size() == 4 and main.weather_today == "clear" and main.post_victory_explore == false, "S13: Legacy save defaults discovery, landmarks, weather safely")
	_assert(int(main.peddler.get("coins", 0)) == 0 and main.get_region_count() == 4, "S13: Legacy save keeps peddler defaults & island list")

	# --- 9. 디버그 단축 가드 (F9) ---
	main.restart_game()
	main.debug_mode = false
	_assert(main.apply_debug_action("night") == false and main.phase == main.Phase.DAY, "S13: Debug actions ignored when debug mode off")
	main.debug_mode = true
	_assert(main.apply_debug_action("night") == true and main.phase == main.Phase.NIGHT and main.wave_spawn_queue == 0, "S13: Debug night action switches phase without wave")
	_assert(main.apply_debug_action("rain") == true and main.is_raining() == true, "S13: Debug rain action forces rain")
	_assert(main.apply_debug_action("shipyard") == true and is_equal_approx(main.king_x, 1350.0), "S13: Debug teleport to shipyard works")
	main.apply_debug_action("day")
	main.apply_debug_action("clear_rain")
	main.debug_mode = false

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
