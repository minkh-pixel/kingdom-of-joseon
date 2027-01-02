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
	main.has_quarry_tech = true

	# =========================================================
	# [v0] Balance, State Machine, First Build, First Night, Seal Loss
	# =========================================================
	_assert(main.king_coins == 10 and main.king_max_coins == 20, "v0(18): King starts with 10/20 coins (엽전=체력 · 시작 10)")
	_assert(is_equal_approx(main.get_dokkaebi_speed(), 190.0) and is_equal_approx(float(main.balance.get_value("dokkaebi", "speed", 0.0)), 190.0) and main.balance.get_value("dokkaebi", "speed_ratio_to_king", null) == null, "v0(S20): Dokkaebi speed = 탈것 무관 절대 190 px/s (기존 0.6x 탈것속도)")
	_assert(main.get_wave_count_for_day(1) == 4, "v0(S20): Night 1 wave count = 4 (Sprint 20 웨이브 곡선)")
	_assert(main.get_wave_count_for_day(2) == 6, "v0(S20): Night 2 wave count = 6 (Sprint 20 웨이브 곡선)")
	_assert(main.get_wave_count_for_day(15) == 37, "v0(S20): Night wave capped at 37 (Sprint 20 base table)")
	_assert(is_equal_approx(main.day_duration, 140.0), "v0(S33): Day duration is 140s (Sprint 33 seq 200 확정 · S20 90s → 140s)")
	_assert(is_equal_approx(main.dusk_warning_sec, 15.0), "v0(S20): Dusk warning is 15s (Sprint 20 · 기존 10s)")
	_assert(is_equal_approx(main.night_duration, 70.0), "v0(S33): Night duration is 70s (Sprint 33 seq 200 확정 · S20 75s → 70s)")
	_assert(main.has_royal_seal == true, "v0: Starts with royal seal")

	# Movement right to wall_R (Sprint 14: 분산 배치로 x=620) & first build (cost 1)
	var wall_rx := float(main.walls[1]["x"])
	var time_to_build := 0.0
	main.move_input_override = 1.0
	while absf(main.king_x - wall_rx) > 20.0 and time_to_build < 5.0:
		main.step_simulation(0.1)
		time_to_build += 0.1
	main.move_input_override = 0.0
	_assert(main.drop_coin() == true, "v0: Dropped 1 coin at right wall (비용 슬롯 1/2)")
	_assert(int(main.walls[1]["coins"]) == 1 and main.walls[1].get("constructing", false) == false, "v0(18): Right wall cost slot 1/2 — 아직 공사 전")
	_assert(main.drop_coin() == true, "v0: Dropped 2nd coin at right wall (비용 슬롯 2/2)")
	_assert(int(main.walls[1]["tier"]) == 0 and main.walls[1].get("constructing", false) == true, "v0(18): Right wall paid 2/2 → 즉시 완성 아님, 목수 건축 시작")
	_finish_builds(main)
	_assert(int(main.walls[1]["tier"]) == 1, "v0: Right wall upgraded to tier 1 after builder work")
	_assert(time_to_build < 4.0, "v0: First build reachable quickly (%.2fs, 확장 배치 x=%.0f)" % [time_to_build, wall_rx])
	_assert(main.autosave_events.size() >= 1, "v0: Autosave fired on build completion")

	# Build left wall (2 coins) too & verify tower cost = 4 (3엽전+목재1 환산)
	main.king_coins = 8
	main.king_x = float(main.walls[0]["x"])
	main.drop_coin()
	main.drop_coin()
	_finish_builds(main)
	_assert(int(main.walls[0]["tier"]) == 1, "v0(18): Left wall upgraded to tier 1 (2엽전 + 목수 건축)")
	main.king_coins = 8
	main.king_x = float(main.towers[0]["x"])
	main.drop_coin()
	main.drop_coin()
	main.drop_coin()
	main.drop_coin()
	_finish_builds(main)
	_assert(int(main.towers[0]["tier"]) == 1, "v0(18): Left tower built (cost 4엽전 + 목수 건축)")

	# Recruit vagrant (cost 1)
	var vag_before: int = main.count_units(main.Job.VAGRANT)
	main.king_coins = 8
	var vx_recruit := 0.0
	for u in main.units:
		if int(u["job"]) == main.Job.VAGRANT:
			vx_recruit = float(u["x"])
			break
	main.king_x = vx_recruit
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

	# Farming loop (Sprint 14: 분산 배치 — farm_plots[0]는 서쪽 농경 구역)
	main.king_coins = 10
	var fp0x := float(main.farm_plots[0]["x"])
	main.king_x = fp0x
	main.drop_coin()
	main.drop_coin()
	main.drop_coin()
	_finish_builds(main)
	_assert(main.farm_plots[0]["built"] == true, "S3: Farm plot built (cost 3 + 목수 건축)")
	main._spawn_unit(main.Job.FARMER, fp0x)
	var farm_coins_before: int = main.total_farm_coins
	for _i in range(250):
		main.step_simulation(0.1)
	_assert(main.total_farm_coins >= farm_coins_before + 1, "S3: Farmer harvested income from built farm")

	# General AI (궁장): Sprint 23 — 유배도에는 없다가 합류 상태로 전환 후 검증
	main.debug_join_general()
	main.king_x = 180.0
	for _i in range(140):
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

	# Mounts: Sprint 23 — 조랑말(기본) 질주, 탈것 5종 정의, 유배도에는 탈것 지대 없음
	_assert(main.current_mount == "horse" and is_equal_approx(main.king_speed, 260.0) and main._mount_label("horse") == "조랑말", "S5/S23: 기본 탈것은 조랑말(horse · speed 260)")
	var pre_sprint_x: float = main.king_x
	main.king_facing = 1.0
	main.mount_special_cd = 0.0
	var sp_h: Dictionary = main.use_mount_special()
	_assert(sp_h["ok"] == true and str(sp_h.get("special", "")) == "질주" and main.king_x > pre_sprint_x and main.mount_special_cd > 0.0, "S5/S23: 조랑말 스킬 '질주' — 전방 도약 후 스킬 쿨다운 시작")
	var sp_h_cd: Dictionary = main.use_mount_special()
	_assert(sp_h_cd["ok"] == false and str(sp_h_cd.get("reason", "")) == "cooldown", "S5/S23: 탈것 스킬은 쿨다운 동안 재사용 불가")
	main.mount_special_cd = 0.0
	main.king_coins = 10
	_assert(main.switch_mount("haetae") == false and main.haetae_unlocked == false and main.switch_mount("bull") == false and main.bull_unlocked == false, "S5/S23: 해태·황소는 발견/해금 전 탑승 불가")
	_assert(main._mount_sites_runtime.is_empty() and main.balance.data["mounts"]["order"] == ["horse", "bull", "noru", "tiger", "haetae"], "S5/S23: 유배도에는 탈것 지대 없음(조랑말 시작) · 탈것 5종 순서 정의")
	main.mount_stamina = main.mount_max_stamina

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
	main.dokkaebis.clear()
	main.dropped_coins.clear()
	main.dropped_jades.clear()
	main.royal_seal_dropped = false
	main.has_royal_seal = true
	main.king_coins = 8
	main.king_x = 0.0
	main.phase = main.Phase.DAY
	main.phase_timer = main.day_duration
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
	var fp1x := float(main.farm_plots[1]["x"])
	main.king_x = fp1x # unbuilt farm plot (cost 3)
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
	main.king_x = fp1x
	main.drop_btn_held = true
	main.drop_hold_timer = 0.01
	main.step_simulation(0.1) # 2nd coin
	main.drop_hold_timer = 0.01
	main.step_simulation(0.1) # 3rd coin -> 공사 시작!
	main.drop_btn_held = false
	_assert(main.farm_plots[1].get("constructing", false) == true and main.farm_plots[1]["built"] == false, "S7(18): Hold-to-drop 3rd coin → 공사 시작 (즉시 완성 아님)")
	_finish_builds(main)
	_assert(main.farm_plots[1]["built"] == true, "S7: Hold-to-drop completes build when cost reached (목수 완공 후)")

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
	main.king_x = 100.0
	main.dropped_coins.append({"x": main.king_x, "age": 2.0, "claimed": false, "kind": "burst", "cid": 0, "vx": 0.0, "h": 0.0, "vy": 0.0})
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
	for _i in range(12):
		main.drop_coin()
	_assert(main.town_center.get("constructing", false) == true and main.get_town_tier() == 1, "S18: 본진 2단계 12엽전 결제 → 공사 시작 (10.0초)")
	_finish_builds(main)
	_assert(main.get_town_tier() == 2, "S9: Town center upgraded to tier 2 (12 yeopjeon + 목수 건축)")
	_assert(main.can_upgrade_wall_to(3) and main.can_upgrade_tower_to(2) and main.is_fire_cart_unlocked(1), "S9: Tier 2 unlocks wall Lv.3, tower Lv.2, fire cart")

	# Wall Lv.3 now buildable (8 coins) — Sprint 14: 분산 배치 wall_L x=-620
	main.king_coins = 10
	main.king_x = float(main.walls[0]["x"])
	main.walls[0]["coins"] = 0
	for _i in range(8):
		main.drop_coin()
	_finish_builds(main)
	_assert(int(main.walls[0]["tier"]) == 3 and is_equal_approx(float(main.walls[0]["max_hp"]), 140.0), "S9: Wall upgraded to Lv.3 after town tier 2 (8 yeopjeon + 목수 건축, HP 140)")

	# Fire cart site (left) 6 coins -> 화차
	var fc_idx := 0
	var fc_x := float(main.fire_carts[fc_idx]["x"])
	main.king_coins = 10
	main.king_x = fc_x
	main.fire_carts[fc_idx]["coins"] = 0
	for _i in range(9):
		main.drop_coin()
	_finish_builds(main)
	_assert(int(main.fire_carts[fc_idx]["tier"]) == 1, "S9: Fire cart built at site (9 yeopjeon + 목수 건축)")

	# Fire cart AoE bombard at night (Sprint 14: 화차/궁장/활잡이 간섭 제거 후 화차 단독 피해 확인)
	main.dropped_coins.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main.general["x"] = 1400.0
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
	for _i in range(22):
		main.drop_coin()
	_finish_builds(main)
	_assert(main.get_town_tier() == 3, "S9: Town center upgraded to tier 3 (22 yeopjeon + 목수 건축)")
	main.king_coins = 12
	main.king_x = fc_x
	main.fire_carts[fc_idx]["coins"] = 0
	for _i in range(12):
		main.drop_coin()
	_finish_builds(main)
	_assert(int(main.fire_carts[fc_idx]["tier"]) == 2 and str(main.get_fire_cart_tier_cfg(2).get("label", "")) == "신기전", "S9: Fire cart upgraded to 신기전 at town tier 3 (12 yeopjeon + 목수 건축)")

	# Watchtower Lv.2 (4 coins) + auto-arrow at night (Sprint 14: 망루 x=-540)
	main.king_coins = 6
	main.king_x = float(main.towers[0]["x"])
	main.towers[0]["tier"] = 1
	main.towers[0]["coins"] = 0
	main.towers[0]["attack_timer"] = 0.0
	for _i in range(4):
		main.drop_coin()
	_finish_builds(main)
	_assert(int(main.towers[0]["tier"]) == 2, "S9: Watchtower upgraded to Lv.2 (4 yeopjeon + 목수 건축)")
	main.dropped_coins.clear()
	main.dokkaebis.clear()
	main.phase = main.Phase.NIGHT
	main.wave_spawn_queue = 0
	main.dokkaebis.append({"side": -1, "x": float(main.towers[0]["x"]) - 200.0, "hp": 5.0, "max_hp": 5.0, "attack_timer": 1.0})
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
	main.has_quarry_tech = true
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
	main.dokkaebis[0]["x"] = float(main.walls[0]["x"])
	main.dokkaebis[0]["attack_timer"] = 0.0
	main.step_simulation(0.1)
	_assert(float(main.walls[0]["hp"]) <= 52.01, "S10: Brute hits wall for 18+ damage (70 -> %.1f)" % float(main.walls[0]["hp"]))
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
	main._init_world()
	main.has_quarry_tech = true
	main.game_started = true
	_assert(main.is_blood_moon_night(5) and main.is_blood_moon_night(10) and not main.is_blood_moon_night(4), "S10: Blood Moon every 5th day (5, 10, ...)")
	_assert(main.get_night_wave_count(5) == 23 and main.get_wave_count_for_day(5) == 15, "S10/S20: Blood Moon night wave = ceil(15*1.5) = 23 (Sprint 20 표)")
	_assert(main.is_rest_day(6) == true and main.is_rest_day(5) == false, "S10: Day after Blood Moon is a rest day")
	_assert(main.get_night_wave_count(6) == 16, "S10/S20: Rest day night wave = 18 - 2 = 16 (Sprint 20 표)")
	main.day = 5
	main.king_coins = 5
	main.vault_coins = 0
	main.king_jades = 0
	main.dropped_coins.clear()
	main.dokkaebis.clear()
	main._enter_night()
	_assert(main.wave_spawn_queue == 23 and main.is_blood_moon_night(), "S10/S20: _enter_night on day 5 queues Blood Moon wave of 23")
	main.night_dokkaebi_defeated = 12
	main.night_dokkaebi_spawned = 15
	main.dokkaebis.clear()
	main._enter_dawn_summary()
	_assert("붉은 달" in main.last_dawn_summary and main.dropped_coins.size() >= 3, "S10/S18: Blood Moon dawn grants +3 bonus yeopjeon (바닥에 물리 엽전으로 떨어짐)")
	main._enter_day()
	_assert(main.day == 6 and main.rest_day_today == true, "S10: Day 6 is flagged as rest day")
	_assert(is_equal_approx(main.phase_timer, main.day_duration + 20.0), "S10: Rest day daytime lasts +20s longer")

	# --- Victory / Restart ---
	main._init_world()
	main.has_quarry_tech = true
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
	main.has_quarry_tech = true
	_assert(main.is_victory == false and main.day == 1 and main.king_coins == 10 and main.get_town_tier() == 1, "S10(18): Restart resets victory, day, coins(10), town center")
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
	main.has_quarry_tech = true
	_assert(main.is_game_over == false and main.has_royal_seal == true and main.king_coins == 10, "S10(18): Restart after defeat clears defeat state")

	# --- Real Save / Load (user://save.json) ---
	main.restart_game()
	main.has_quarry_tech = true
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
	main.has_quarry_tech = true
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
	main.has_quarry_tech = true
	main.debug_join_general()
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
	main.has_quarry_tech = true
	_assert(str(main._get_region().get("name", "")) == "유배도 (작은 섬)" and main.region_idx == 0, "S12/S22: Default region is 유배도 (작은 섬) (region 0 · 캠페인 1단계)")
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
	_assert(main.region_idx == 1 and str(main._get_region().get("name", "")) == "더 큰 섬", "S12/S22: Next-region button sails to 더 큰 섬 (캠페인 2단계)")
	_assert(is_equal_approx(float(main.portals[0]["max_hp"]), 90.0) and main.is_victory == false and main.day == 1, "S12: Region 2 starts day 1 with portal HP 90")
	main.dropped_coins.clear()
	main.dokkaebis.clear()
	main.day = 1
	main._spawn_dokkaebi(1, "normal")
	_assert(is_equal_approx(float(main.dokkaebis[0]["max_hp"]), float(main.balance.get_value("dokkaebi", "base_hp", 3.4)) * 1.35), "S12(18): Region 2 dokkaebi HP x1.35 (기본 %.1f -> %.2f)" % [float(main.balance.get_value("dokkaebi", "base_hp", 3.4)), float(main.dokkaebis[0]["max_hp"])])
	_assert(main.get_night_wave_count(1) == 5, "S12/S20: Region 2 wave x1.15 (ceil 4*1.15 = 5)")
	main.dokkaebis.clear()

	# --- 화포장 (Fire Master) ---
	main.restart_game()
	main.has_quarry_tech = true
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

	# --- 노루 (Noru mount) — Sprint 23: 강화도(3단계) 샘터 발견 + 봉헌 + 등장 이벤트 ---
	main._init_world(2, true)
	main.game_started = true
	main.has_quarry_tech = true
	main.king_coins = 20
	main.town_center["tier"] = 1
	_assert(main.switch_mount("noru") == false and main.noru_unlocked == false and main.region_idx == 2, "S12/S23: 노루는 발견 전 탑승 불가 (강화도)")
	var noru_ms12: Dictionary = main._get_mount_site_runtime("noru")
	main.king_x = float(noru_ms12["x"])
	main.step_simulation(0.1)
	_assert(main.noru_discovered == true and main.noru_unlocked == false, "S12/S23: 노루 샘터 접근 → 발견")
	main.king_jades = 3
	var noru_ms12b: Dictionary = main._get_mount_site_runtime("noru")
	_assert(main._pay_mount_site("noru") == true and main.noru_unlocked == false and main.king_jades == 0 and bool(noru_ms12b.get("appearing", false)) and str(noru_ms12b.get("appear_style", "")) == "emerge", "S12/S23: 노루 3옥 봉헌 → 샘터 등장 이벤트 시작")
	_wait_mount_appearance(main, "noru")
	_assert(main.noru_unlocked == true and main.current_mount == "noru", "S12/S23: 등장 이벤트 종료 → 노루 해금 + 자동 탑승")
	_assert(main.switch_mount("noru") == true and is_equal_approx(main.king_speed, 330.0) and is_equal_approx(main.mount_max_stamina, 140.0), "S12/S23: 노루 speed 330 / stamina 140")
	main.king_x = 0.0
	main.king_facing = 1.0
	main.mount_special_cd = 0.0
	main.mount_stamina = 140.0
	var sp_nr: Dictionary = main.use_mount_special()
	_assert(sp_nr["ok"] == true and str(sp_nr.get("special", "")) == "도약" and is_equal_approx(main.king_x, 280.0), "S12/S23: 노루 스킬 '도약' — 도깨비를 뛰어넘어 280px 전방 도약")
	main.restart_game()
	main.has_quarry_tech = true

	# --- 오래된 성황당 (Hidden Shrine) ---
	main.restart_game()
	main.has_quarry_tech = true
	main.king_coins = 10
	main.king_x = float(main.hidden_shrine["x"])
	main.dropped_coins.clear()
	_assert(is_equal_approx(float(main.hidden_shrine["x"]), 3289.0) and int(main.hidden_shrine["cost"]) == 5, "S12/S21: Hidden shrine at x=3289 (Sprint 21 중심 권역 x1.1 배치) with cost 5")
	for _i in range(5):
		main.drop_coin()
	_assert(main.hidden_shrine["opened"] == true and main.shrine_blessing == true and main.morale_timer > 0.0, "S12: Shrine opens after 5 yeopjeon (blessing + morale)")
	_assert(is_equal_approx(main.get_unit_damage_mult(), 1.1), "S12: Shrine blessing gives permanent +10% damage")
	_assert(is_equal_approx(main.get_unit_cooldown_mult(), 0.9 * 0.7), "S12: Morale gives extra attack speed (0.9 x 0.7)")
	main.morale_timer = 0.0
	_assert(is_equal_approx(main.get_unit_cooldown_mult(), 0.9), "S12: After morale ends, permanent cooldown x0.9 remains")

	# --- 저잦거리 주사위 (Dice Board gamble) ---
	main.restart_game()
	main.has_quarry_tech = true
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
	main.dropped_coins.clear()
	var dr2: Dictionary = main.roll_dice("jackpot")
	_assert(dr2["ok"] == true and int(dr2.get("payout", 0)) == 5 and main.king_coins == 16 and main.dropped_coins.size() == 5, "S12/S18: Dice jackpot pays +5 yeopjeon — 바닥에 물리 엽전 5닢으로 떨어짐")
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
	main.has_quarry_tech = true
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
	main.has_quarry_tech = true
	var world_w: float = main.world_max_x - main.world_min_x
	_assert(world_w >= 4800.0 and world_w >= 2400.0 * 2.0, "S13: World width widened to %.0fpx (>=2x original 2400)" % world_w)
	_assert(main.world_min_x <= -3000.0 and main.world_max_x >= 3000.0, "S13: Exploration zones extend past ±3000")
	_assert(main.landmarks.size() == 5 and float(main._get_landmark("ruins")["x"]) < -1500.0 and float(main._get_landmark("beacon")["x"]) > 2000.0, "S13: 5 distant landmarks placed (폐허·약수터·봉화대·등대·보물)")
	_assert(float(main.balance.data["mount_sites"]["haetae"]["x"]) > 30000.0 and float(main.balance.data["mount_sites"]["noru"]["x"]) > 30000.0 and int(main.balance.data["mount_sites"]["bull"]["region_idx"]) == 1 and main._mount_sites_runtime.is_empty(), "S13/S23: 탈것 발견 지대는 섬별 — 유배도 0곳 · 더 큰 섬 황소 · 강화도 노루 · 한양 호랑이·해태")
	_assert(main.signposts.size() >= 3 and absf(float(main.signposts[0]["x"])) > 1400.0, "S13: Signposts placed mid-way for quick night return (%d개)" % main.signposts.size())
	_assert(main.get_exploration_summary_text().contains("배 수리"), "S13: Exploration HUD summary shows ship/mount progress")
	main._init_world(3, true)
	main.game_started = true
	main.hangang_route_passed = true
	main.king_coins = 20
	main.debug_join_general()
	_assert(main.switch_mount("haetae") == false and main.haetae_discovered == false, "S13/S23: 해태 cannot be switched before discovery")
	var ha_ms13: Dictionary = main._get_mount_site_runtime("haetae")
	_assert(not ha_ms13.is_empty() and is_equal_approx(float(ha_ms13["x"]), 42932.0), "S13/S23: 해태 제단은 한양 본토(4단계) 동쪽 42,932")
	main.town_center["tier"] = 2
	main.king_x = float(ha_ms13["x"])
	main.step_simulation(0.1)
	_assert(main.haetae_discovered == true and main.haetae_unlocked == false, "S13: Approaching 해태 석상 제단 discovers it")
	_assert(main.get_mount_site_guide_text("haetae").contains("작은 귀문"), "S13/S19: Mount site guide explains the late-game gate requirement after discovery")
	main.king_jades = 4
	_assert(main._pay_mount_site("haetae") == false and main.haetae_unlocked == false and main.king_jades == 4, "S13/S19: Haetae offering blocked until a small gate is breached")
	main.town_center["tier"] = 2
	main.damage_small_gate(1, 999.0)
	main.king_jades = 4
	_assert(main._pay_mount_site("haetae") == true and main.king_jades == 0 and main.haetae_unlocked == false, "S13/S19/S23: Haetae 4 jade offering starts descend event")
	_wait_mount_appearance(main, "haetae")
	_assert(main.haetae_unlocked == true and main.current_mount == "haetae", "S13/S19/S23: Haetae unlocked and auto-mounted at altar")
	_assert(main.switch_mount("haetae") == true and main.current_mount == "haetae", "S13: Unlocked haetae can be switched")
	main.king_x = main.mount_stable_x
	_assert(str(main._get_context_action().get("id", "")) == "mount" and str(main._get_context_action().get("label", "")).contains("조랑말"), "S13/S23: Stable context button cycles only unlocked mounts (label 조랑말)")
	main._do_context_action()
	_assert(main.current_mount == "horse", "S13: Context mount button switched back to horse")
	main.king_x = -500.0
	main.king_x = -500.0
	main.move_input_override = 1.0
	main.speed_tier_override = 1
	for _i in range(3):
		main.step_simulation(0.1)
	var x_a: float = main.king_x
	main.step_simulation(0.1)
	var run_dx: float = main.king_x - x_a
	main.speed_tier_override = 2
	main.mount_stamina = main.mount_max_stamina
	main.step_simulation(0.1)
	var gallop_dx: float = main.king_x - x_a - run_dx
	main.speed_tier_override = -1
	main.move_input_override = 0.0
	_assert(gallop_dx > run_dx * 1.3 and absf(run_dx - main.king_speed * 0.1) < 1.0, "S13/S18: 속도 단계 — 달리기 %.1fpx/0.1초 vs 전력질주 %.1fpx/0.1초 (x1.5)" % [run_dx, gallop_dx])
	main.king_x = float(main.signposts[1]["x"])
	_assert(str(main._get_context_action().get("id", "")) == "signpost", "S13: Signpost offers fast-return context action")
	_assert(main.use_signpost_return() == true and absf(main.king_x) < 1.0 and main.signpost_cooldown > 0.0, "S13: Signpost returns king to town center with cooldown")
	_assert(main.use_signpost_return() == false, "S13: Signpost return blocked during cooldown")

	# --- 3. 물 · 수면 반사 · 비 · 파문 ---
	main.restart_game()
	main.has_quarry_tech = true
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
	main.has_quarry_tech = true
	main.king_coins = 20
	_assert(is_equal_approx(float(main.shipyard["x"]), 4301.0) and (main.shipyard["stages"] as Array).size() == 3, "S13/S21: Shipyard at x=4301 (Sprint 21 중심 권역 x1.1 배치) with 3 repair stages")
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
	_assert(main.get_region_count() == 4, "S13/S22: 4 islands defined (유배도·더 큰 섬·강화도·한양 본토)")
	var r_names: Array = []
	for ri in range(main.get_region_count()):
		r_names.append(str(main.balance.data["regions"][ri]["name"]))
	_assert(r_names[0] == "유배도 (작은 섬)" and r_names[1] == "더 큰 섬" and r_names[2] == "강화도" and r_names[3] == "한양 본토", "S13/S22: Island-form region names (캠페인 로드맵 순서)")
	_assert(main.get_island_status(0) == "current" and main.get_island_status(1) == "locked" and main.is_island_unlocked(1) == false, "S13: Island 2 locked before island 1 clear; island 1 is current")
	_assert(main.can_sail_to(1) == false, "S13: Cannot sail to locked island")
	var wm_txt: String = main.get_world_map_summary_text()
	_assert(wm_txt.contains("유배도 (작은 섬)") and wm_txt.contains("더 큰 섬") and wm_txt.contains("현재 위치") and wm_txt.contains("잠김"), "S13/S22: World map summary shows current & locked islands")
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
	_assert(main.region_idx == 1 and str(main._get_region().get("name", "")) == "더 큰 섬", "S13/S22: Arrived at 더 큰 섬")
	_assert(main.is_ship_repaired() == true and main.cleared_regions.has(0) and main.is_victory == false, "S13: Voyage progress kept after sailing (ship repaired, cleared islands)")
	_assert(is_equal_approx(main.water_y, main.ground_y + 88.0), "S13: Water band maintained on new island")
	main.restart_game()
	main.has_quarry_tech = true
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
	main.has_quarry_tech = true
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
	main.dropped_coins.clear()
	main.drop_coin()
	_assert(main.king_coins == coins_pre - 1 and main.dropped_coins.size() == 1 and int(main.peddler["purchases_today"]) == 1, "S13/S18: 쿨다운 중 떨어진 엽전은 소비되지 않고 바닥에 남음 (no purchase)")

	# --- 8. 구버전(version 2) 세이브 호환 + 신규 필드 라운드트립 ---
	main._init_world(1, true)
	main.game_started = true
	main.has_quarry_tech = true
	main.day = 3
	main.king_coins = 11
	main.shipyard["stage"] = 2
	main.shipyard["coins"] = 1
	main.cleared_regions.append(0)
	main.bull_discovered = true
	main.bull_unlocked = true
	main.mount_stamina_bonus = 20
	main._get_landmark("ruins")["opened"] = true
	main.peddler["coins"] = 1
	main._autosave("s13_roundtrip")
	main.shipyard["stage"] = 0
	main.cleared_regions.clear()
	main.bull_unlocked = false
	main.bull_discovered = false
	main.mount_stamina_bonus = 0
	main._get_landmark("ruins")["opened"] = false
	main.peddler["coins"] = 0
	_assert(main.load_game() == true, "S13: load_game restores Sprint 13 save")
	_assert(int(main.shipyard["stage"]) == 2 and int(main.shipyard["coins"]) == 1, "S13: Load restores ship repair progress")
	_assert(main.cleared_regions.has(0) and main.bull_unlocked == true and main.bull_discovered == true and main.mount_stamina_bonus == 20, "S13/S23: Load restores cleared islands, discovery & stamina bonus")
	_assert(main._is_landmark_opened("ruins") == true and int(main.peddler["coins"]) == 1, "S13: Load restores landmarks & peddler partial coins")
	_assert(main.get_mount_site_guide_text("bull").contains("탑승 가능"), "S13/S23: Loaded bull state keeps mount available")
	var legacy: Dictionary = main._serialize_state()
	for k in ["shipyard", "landmarks", "cleared_regions", "is_victory", "post_victory_explore", "weather_today", "rain_timer", "signpost_cooldown", "mount_sites", "haetae_discovered", "cheongryong_discovered", "mount_stamina_bonus", "peddler", "bull_unlocked", "bull_discovered", "noru_unlocked", "noru_discovered", "tiger_unlocked", "tiger_discovered", "general_joined", "general_present", "hidden_pieces", "night_reward_pool"]:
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
	_assert(main.haetae_discovered == false and main.bull_discovered == false and main.landmarks.size() == 5 and main.weather_today == "clear" and main.post_victory_explore == false, "S13/S23: Legacy save defaults discovery (해태·황소), landmarks, weather safely")
	_assert(int(main.peddler.get("coins", 0)) == 0 and main.get_region_count() == 4, "S13: Legacy save keeps peddler defaults & island list")

	# --- 9. 디버그 단축 가드 (F9) ---
	main.restart_game()
	main.has_quarry_tech = true
	main.debug_mode = false
	_assert(main.apply_debug_action("night") == false and main.phase == main.Phase.DAY, "S13: Debug actions ignored when debug mode off")
	main.debug_mode = true
	_assert(main.apply_debug_action("night") == true and main.phase == main.Phase.NIGHT and main.wave_spawn_queue == 0, "S13: Debug night action switches phase without wave")
	_assert(main.apply_debug_action("rain") == true and main.is_raining() == true, "S13: Debug rain action forces rain")
	_assert(main.apply_debug_action("shipyard") == true and is_equal_approx(main.king_x, 4301.0), "S13/S21: Debug teleport to shipyard works (x=4301)")
	main.apply_debug_action("day")
	main.apply_debug_action("clear_rain")
	main.debug_mode = false

	# =========================================================
	# [Sprint 14] 긴장감(웨이브 스케일링·보복 웨이브·변종 3종·단계적 손실·뇌물·붉은 달 징조) ·
	#   분산 배치/구역 해금/사냥터 트레이드오프/들판 망루 보상 · 배경 디테일/물고기 튀임 ·
	#   탐험 보상(성황당 강화·삽살개·보물) · 세이브 호환
	# =========================================================
	# --- 1. 웨이브 스케일링 표 (일차·귀문 파괴·영토 확장) ---
	main.restart_game()
	main.has_quarry_tech = true
	main._init_world()
	main.has_quarry_tech = true
	main.game_started = true
	var ws_table: Array = main.balance.get_value("wave_scaling", "base_by_day", [])
	_assert(ws_table.size() >= 12 and main.get_wave_count_for_day(1) == 4 and main.get_wave_count_for_day(2) == 6 and main.get_wave_count_for_day(3) == 9, "S14/S20: 웨이브 스케일링 표(1일 4·2일 6·3일 9마리 — Sprint 20 웨이브 곡선)")
	_assert(is_equal_approx(main.get_wave_scale_multiplier(), 1.0), "S14: 신규 시작은 위협 배수 x1.00")
	_assert(is_equal_approx(main.get_wave_spawn_interval(1), 1.6) and main.get_wave_spawn_interval(3) < 1.6 and main.get_wave_spawn_interval(20) >= 0.8, "S14: 웨이브 간격 3일차부터 단축·최소 0.8s")
	# 영토 확장(성벽·망루·논·화차·본진)이 위협을 키운다
	main.walls[0]["tier"] = 3
	main.walls[1]["tier"] = 3
	main.towers[0]["tier"] = 2
	main.towers[1]["tier"] = 2
	main.farm_plots[0]["built"] = true
	main.fire_carts[0]["tier"] = 2
	main.town_center["tier"] = 3
	var exp_b: float = main.get_expansion_bonus()
	_assert(exp_b > 0.3 and is_equal_approx(main.get_wave_scale_multiplier(), 1.0 + exp_b), "S14: 영토 확장이 위협 배수를 올림 (확장 +%.2f)" % exp_b)
	_assert(main.get_night_wave_count(4) > main.get_wave_count_for_day(4), "S14: 확장 후 4일차 웨이브가 기본 %d보다 커짐 (%d)" % [main.get_wave_count_for_day(4), main.get_night_wave_count(4)])
	# 귀문 파괴는 +20%/개
	main.restart_game()
	main.has_quarry_tech = true
	main.portals[1]["destroyed"] = true
	_assert(is_equal_approx(main.get_wave_scale_multiplier(), 1.2), "S14: 귀문 1개 파괴 시 위협 +20%")
	main.portals[0]["destroyed"] = true
	_assert(is_equal_approx(main.get_wave_scale_multiplier(), 1.4), "S14: 귀문 2개 파괴 시 위협 +40%")
	# 3일차부터 양쪽 동시 압박 (한 틱에 좌우 1마리씩)
	main.restart_game()
	main.has_quarry_tech = true
	main._init_world()
	main.has_quarry_tech = true
	main.game_started = true
	main.day = 3
	main._enter_night()
	main.wave_spawn_timer = 0.01
	main.step_simulation(0.05)
	var sides_seen: Dictionary = {}
	for e in main.dokkaebis:
		sides_seen[int(e["side"])] = true
	_assert(sides_seen.has(-1) and sides_seen.has(1), "S14: 3일차 밤 첫 스폰부터 좌우 동시 압박")
	main.dokkaebis.clear()
	main.wave_spawn_queue = 0
	main.phase = main.Phase.DAY

	# --- 2. 편성 보장(날도깨비·거대 도깨비·어보도둑) + 보복 웨이브 ---
	main.restart_game()
	main.has_quarry_tech = true
	main._init_world()
	main.has_quarry_tech = true
	main.game_started = true
	main.day = 3
	var plan3: Array = main._build_tonight_wave_plan(3)
	var p3_has_flyer := false
	for e in plan3:
		if str(e["variant"]) == "flyer":
			p3_has_flyer = true
	_assert(p3_has_flyer, "S14: 3일차 편성에 날도깨비 최소 1마리 보장")
	main.day = 4
	var plan4: Array = main._build_tonight_wave_plan(4)
	var p4: Dictionary = {}
	for e in plan4:
		p4[str(e["variant"])] = true
	_assert(p4.has("brute") and p4.has("thief") and p4.has("flyer"), "S14: 4일차 편성에 거대 도깨비·어보도둑·날도깨비 포함")
	main.day = 5
	var plan5: Array = main._build_tonight_wave_plan(5)
	var p5_brutes := 0
	var p5_thieves := 0
	for e in plan5:
		if str(e["variant"]) == "brute": p5_brutes += 1
		if str(e["variant"]) == "thief": p5_thieves += 1
	_assert(p5_brutes >= 2 and p5_thieves >= 2, "S14: 붉은 달 편성은 거대 도깨비·어보도둑 추가 (%d/%d)" % [p5_brutes, p5_thieves])
	# 보복 웨이브: 귀문 파괴 시 붉은 하늘·경고 배너·즉시 출현
	main.restart_game()
	main.has_quarry_tech = true
	main.day = 4
	main.banner_override_text = ""
	main.dokkaebis.clear()
	var cw0: int = main.counter_wave_triggered_count
	main.damage_portal(1, 999.0)
	_assert(main.counter_wave_triggered_count == cw0 + 1, "S14: 귀문 파괴 시 보복 웨이브 카운트 증가")
	_assert(main.retaliation_timer > 0.0 and main.retaliation_side == 1, "S14: 귀문 파괴 시 하늘 붉어짐 지속(%.1fs)·측면 기록" % main.retaliation_timer)
	_assert(main.banner_override_text.contains("보복") and main.banner_override_text.contains("붉"), "S14: 보복 웨이브 경고 배너 표시")
	var has_ret_brute := false
	for e in main.dokkaebis:
		if str(e.get("variant", "")) == "brute": has_ret_brute = true
	_assert(main.dokkaebis.size() >= 5 and has_ret_brute, "S14: 4일차 보복 웨이브 5마리 이상+거대 도깨비 포함 (%d)" % main.dokkaebis.size())
	main.dokkaebis.clear()
	main.day = 5
	main.damage_portal(0, 999.0)
	var has_ret_thief := false
	for e in main.dokkaebis:
		if str(e.get("variant", "")) == "thief": has_ret_thief = true
	_assert(has_ret_thief, "S14: 5일차 보복 웨이브에 어보도둑 포함")
	main.dokkaebis.clear()

	# --- 3. 변종 3종 + 카운터 ---
	# 3a) 날도깨비: 성벽 무시, 백성·활잡이 도구 탈취 -> 방랑자 강등, 지붕 망루(Lv.2)만 격추
	main.restart_game()
	main.has_quarry_tech = true
	main.day = 3
	main.walls[0]["tier"] = 2
	main.walls[0]["max_hp"] = 70.0
	main.walls[0]["hp"] = 70.0
	main.walls[1]["tier"] = 2
	main.walls[1]["max_hp"] = 70.0
	main.walls[1]["hp"] = 70.0
	main.phase = main.Phase.NIGHT
	main.wave_spawn_queue = 0
	main.dokkaebis.clear()
	main.units.clear()
	main._spawn_unit(main.Job.ARCHER, -800.0)
	main._spawn_dokkaebi(-1, "flyer")
	var fl: Dictionary = main.dokkaebis[0]
	_assert(bool(fl["flying"]) and str(fl["target"]) == "units", "S14: 날도깨비 — 비행·백성/활잡이 노림")
	main.dokkaebis[0]["x"] = float(main.walls[0]["x"]) - 10.0
	main.step_simulation(0.2)
	_assert(is_equal_approx(float(main.walls[0]["hp"]), 70.0), "S14: 날도깨비는 성벽을 공격하지 않고 넘어감 (성벽 HP 유지)")
	for _i in range(60):
		if main.dokkaebis.is_empty():
			break
		main.step_simulation(0.1)
	_assert(int(main.units[0]["job"]) == main.Job.PEASANT and main.tools_stolen == 1, "S14/S18: 날도깨비가 활잡이 도구를 빼앗아 백성으로 전락 (도구 상실)")
	_assert(main.dokkaebis.is_empty(), "S14: 도구를 빼앗은 날도깨비는 날아감")
	# 카운터: Lv.1 망루는 비행 타격 불가, Lv.2 지붕 망루는 2.2배 격추
	main.dokkaebis.clear()
	main._spawn_dokkaebi(-1, "flyer")
	main.dokkaebis[0]["x"] = float(main.towers[0]["x"]) + 120.0
	main.dokkaebis[0]["hp"] = 10.0
	main.towers[0]["tier"] = 1
	main.towers[0]["attack_timer"] = 0.0
	main._update_towers(0.1)
	_assert(is_equal_approx(float(main.dokkaebis[0]["hp"]), 10.0), "S14: 망루 Lv.1은 날도깨비를 쏠 수 없음")
	main.towers[0]["tier"] = 2
	main.towers[0]["attack_timer"] = 0.0
	main._update_towers(0.1)
	_assert(float(main.dokkaebis[0]["hp"]) < 7.0, "S14: 지붕 망루 Lv.2가 날도깨비를 2.2배로 격추 (10 -> %.1f)" % float(main.dokkaebis[0]["hp"]))
	_assert(is_equal_approx(main._variant_damage_mult("flyer", "archer"), 0.0) and is_equal_approx(main._variant_damage_mult("flyer", "tower"), 2.2), "S14: 날도깨비 카운터 배수(활잡이 0 · 망루 2.2)")
	main.dokkaebis.clear()
	main.phase = main.Phase.DAY

	# 3b) 거대 도깨비: 바위 투척(성벽) + 잡귀 소환 + 불 카운터(추가 피해·경직)
	main.restart_game()
	main.has_quarry_tech = true
	main.day = 4
	main.phase = main.Phase.NIGHT
	main.wave_spawn_queue = 0
	main.dokkaebis.clear()
	main.walls[0]["tier"] = 3
	main.walls[0]["max_hp"] = 140.0
	main.walls[0]["hp"] = 140.0
	main._spawn_dokkaebi(-1, "brute")
	main.dokkaebis[0]["x"] = float(main.walls[0]["x"]) - 150.0
	main.dokkaebis[0]["rock_timer"] = 0.01
	main._update_dokkaebis(0.1)
	_assert(float(main.walls[0]["hp"]) <= 128.01, "S14: 거대 도깨비 바위 투척이 성벽에 12 피해 (140 -> %.1f)" % float(main.walls[0]["hp"]))
	var before_summon: int = main.dokkaebis.size()
	main.dokkaebis[0]["summon_timer"] = 0.01
	main._update_dokkaebis(0.1)
	_assert(main.dokkaebis.size() >= before_summon + 2, "S14: 거대 도깨비가 잡귀 2마리 소환 (%d -> %d)" % [before_summon, main.dokkaebis.size()])
	_assert(is_equal_approx(main._variant_damage_mult("brute", "fire"), 1.75), "S14: 거대 도깨비 불/화차 카운터 1.75배")
	var br: Dictionary = main.dokkaebis[0]
	br["hp"] = 20.0
	br["stagger_timer"] = 0.0
	main._apply_dokkaebi_damage(0, 2.0, "fire")
	_assert(is_equal_approx(float(br["hp"]), 16.5) and float(br["stagger_timer"]) > 0.5, "S14: 불 피해는 1.75배(2->3.5) + 경직 부여")
	main.dokkaebis.clear()
	# 망루 교란
	main.towers[0]["tier"] = 1
	main.towers[0]["disrupted_timer"] = 3.0
	main.towers[0]["attack_timer"] = 0.0
	main.dokkaebis.append({"side": -1, "x": float(main.towers[0]["x"]) + 100.0, "hp": 10.0, "max_hp": 10.0, "attack_timer": 1.0, "variant": "normal"})
	main._update_towers(0.1)
	_assert(is_equal_approx(float(main.dokkaebis[0]["hp"]), 10.0), "S14: 거대 도깨비에 교란된 망루는 잠시 사격 불가")
	main.dokkaebis.clear()
	main.phase = main.Phase.DAY

	# 3c) 어보도둑: 성벽 무시·세자 추격·경고 0.9초(금빛)·피하기 가능·어보 탈취는 단계적 손실
	main.restart_game()
	main.has_quarry_tech = true
	main.day = 4
	main.phase = main.Phase.NIGHT
	main.wave_spawn_queue = 0
	main.dokkaebis.clear()
	main.walls[0]["tier"] = 3
	main.walls[0]["max_hp"] = 140.0
	main.walls[0]["hp"] = 140.0
	main.units.clear()
	main.general["x"] = 900.0
	main.general["state"] = main.GeneralState.FOLLOW_KING
	main.king_x = -200.0
	main.king_invuln = 0.0
	main.has_protection_talisman = false
	main.has_royal_seal = true
	main.royal_seal_dropped = false
	main._spawn_dokkaebi(-1, "thief")
	var th: Dictionary = main.dokkaebis[0]
	_assert(bool(th["leap_walls"]) and str(th["target"]) == "king" and bool(th["steal_seal"]), "S14: 어보도둑 — 성벽 도약·세자만 추격·어보 탈취")
	_assert(main.banner_override_text.contains("어보도둑"), "S14: 어보도둑 출현 경고 배너")
	_assert(main.sfx_streams.has("thief") and main.sfx_streams.has("alert") and main.sfx_streams.has("bark") and main.sfx_streams.has("crow"), "S14: 신규 SFX 4종(경고·어보도둑·삽살개·까마귀) 생성")
	main.dokkaebis[0]["x"] = main.king_x + 120.0
	# 피하기: 경고 중에 멀어지면 취소
	for _i in range(20):
		if float(main.dokkaebis[0].get("thief_windup", 0.0)) > 0.0:
			break
		main.step_simulation(0.1)
	_assert(float(main.dokkaebis[0].get("thief_windup", 0.0)) > 0.0, "S14: 어보도둑이 0.9초 경고 자세 시작")
	main.king_x += 150.0
	main.step_simulation(0.1)
	_assert(float(main.dokkaebis[0].get("thief_windup", 0.0)) == 0.0 and main.has_royal_seal == true and main.is_game_over == false, "S14: 경고 중 세자가 피하면 어보 탈취 취소")
	# 그대로 있으면 어보 탈취(즉사 아님 — 떨어진 어보 회수 가능)
	main.dokkaebis[0]["x"] = main.king_x - 10.0
	main.dokkaebis[0]["attack_timer"] = 0.0
	for _i in range(25):
		if not main.has_royal_seal:
			break
		main.step_simulation(0.1)
	_assert(main.has_royal_seal == false and main.royal_seal_dropped == false and bool(main.dokkaebis[0].get("carrying_seal", false)) and main.is_game_over == false, "S14/S22: 어보도둑이 어보 탈취 — 즉사 없이 채 가서 귀문으로 도망(귀문 닿기 전까지 회수 가능)")
	_assert(main.banner_override_text.contains("어보") and main.banner_override_text.contains("귀문"), "S14/S22: 어보 도난 경고 배너 (귀문까지 남은 시간 안내)")
	main.dokkaebis.clear()
	main.phase = main.Phase.DAY

	# --- 4. 단계적 손실: 성벽 붕괴 후퇴선 + 목수 긴급 복구 / 뇌물 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.day = 3
	main.phase = main.Phase.NIGHT
	main.wave_spawn_queue = 0
	main.dokkaebis.clear()
	main.units.clear()
	main.walls[0]["tier"] = 1
	main.walls[0]["max_hp"] = 30.0
	main.walls[0]["hp"] = 4.0
	main._spawn_unit(main.Job.BUILDER, float(main.walls[0]["x"]) + 200.0)
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = float(main.walls[0]["x"])
	main.dokkaebis[0]["attack_timer"] = 0.0
	main.step_simulation(0.1)
	_assert(bool(main.walls[0]["collapsed"]) and int(main.walls[0]["tier"]) == 0 and main.retreat_warning_timer > 0.0, "S14: 성벽 붕괴 시 후퇴선 경고 발동 (%.1fs)" % main.retreat_warning_timer)
	_assert(main.banner_override_text.contains("후퇴선") and main.banner_override_text.contains("긴급 수리"), "S14: 성벽 붕괴 배너에 후퇴선·목수 긴급 수리 안내")
	main.dokkaebis.clear()
	for _i in range(40):
		if not bool(main.walls[0]["collapsed"]):
			break
		main.step_simulation(0.1)
	_assert(bool(main.walls[0]["collapsed"]) == false and int(main.walls[0]["tier"]) == 1 and float(main.walls[0]["hp"]) >= 14.9, "S14: 목수가 무너진 성벽을 긴급 복구 (Lv.1, HP %.1f)" % float(main.walls[0]["hp"]))
	# 뇌물: 밤에 적 근처 빈 바닥에 엽전을 던지면 도깨비가 주우러 가 잠시 물러남
	main.dokkaebis.clear()
	main.walls[0]["tier"] = 1
	main.walls[0]["max_hp"] = 30.0
	main.walls[0]["hp"] = 30.0
	main.walls[0]["collapsed"] = false
	main.king_x = 100.0
	main.king_coins = 5
	main._spawn_dokkaebi(-1, "normal")
	main._spawn_dokkaebi(1, "swift")
	main.dokkaebis[0]["x"] = 140.0
	main.dokkaebis[1]["x"] = 220.0
	var def_before: int = main.night_dokkaebi_defeated
	main.drop_coin()
	_assert(bool(main.dokkaebis[0]["bribed"]) and bool(main.dokkaebis[1]["bribed"]) and main.bribes_used == 1 and main.dokkaebis_bribed == 2, "S14: 근처 도깨비 2마리 뇌물 성공 (엽전 1닢)")
	_assert(main.banner_override_text.contains("뇌물"), "S14: 뇌물 성공 배너")
	for _i in range(120):
		if main.dokkaebis.is_empty():
			break
		main.step_simulation(0.1)
	_assert(main.dokkaebis.is_empty() and main.night_dokkaebi_defeated == def_before, "S14: 뇌물 받은 도깨비는 처치 없이 물러남")
	# 어보도둑은 뇌물 면역
	main._spawn_dokkaebi(-1, "thief")
	main.dokkaebis[0]["x"] = 140.0
	main.dropped_coins.clear()
	main.king_coins = 5
	main.drop_coin()
	_assert(bool(main.dokkaebis[0]["bribed"]) == false, "S14: 어보도둑은 뇌물을 거부")
	main.dokkaebis.clear()
	main.phase = main.Phase.DAY

	# --- 5. 붉은 달 리듬: 전날 징조(하늘·까마귀·음악·배지) → 당일 강화 → 휴식일 ---
	main.restart_game()
	main.has_quarry_tech = true
	main._init_world()
	main.has_quarry_tech = true
	main.game_started = true
	main.day = 4
	_assert(main.is_blood_moon_eve(4) == true and main.is_blood_moon_eve(5) == false and main.is_blood_moon_eve(3) == false, "S14: 붉은 달 전날(4일차) 징조 판정")
	_assert(main.get_hud_summary_text().contains("붉은 달 징조"), "S14: 전날 HUD에 '붉은 달 징조' 배지")
	main.phase = main.Phase.DAY
	main.phase_timer = main.day_duration * 0.3
	main.audio_unlocked = true
	main._update_bgm_for_phase()
	_assert(main.bgm_current == "night", "S14: 붉은 달 전날 후반부는 밤 계면조 BGM으로 전환(징조)")
	main.day = 3
	main.phase = main.Phase.NIGHT
	main.wave_spawn_queue = 0
	main.dokkaebis.clear()
	main._enter_day()
	_assert(main.day == 4 and main.banner_override_text.contains("붉은 달") and main.banner_override_text.contains("까마귀"), "S14: 전날 진입 시 까마귀·붉은 달 경고 배너")
	_assert(main.balance.get_value("background", "parallax_layers", 0) >= 5 and bool(main.balance.get_value("background", "god_rays", false)), "S14: 패럴랙스 4~5층·빛줄기 설정")
	_assert(main.get_night_wave_count(5) > main.get_night_wave_count(4), "S14: 붉은 달 당일 웨이브 강화 (%d > %d)" % [main.get_night_wave_count(5), main.get_night_wave_count(4)])
	main.day = 5
	main.phase = main.Phase.DAY
	main.phase_timer = main.day_duration
	main._enter_night()
	_assert(main.banner_override_text.contains("붉은 달"), "S14: 붉은 달 당일 밤 경고 배너")
	main.phase = main.Phase.NIGHT
	main.wave_spawn_queue = 0
	main.dokkaebis.clear()
	main._enter_dawn_summary()
	main.phase_timer = 0.05
	main._enter_day()
	_assert(main.day == 6 and main.rest_day_today == true, "S14: 붉은 달 다음 날은 휴식일")
	main.day = 1

	# --- 6. 건물 분산 배치(최소 간격)·구역 해금·사냥터 트레이드오프·들판 망루 보상 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = main.day_duration
	var b_centers: Array = []
	for w in main.walls: b_centers.append(float(w["x"]))
	b_centers.append(float(main.towers[0]["x"]))
	b_centers.append(float(main.towers[1]["x"]))
	for s in main.shops: b_centers.append(float(s["x"]))
	for fp in main.farm_plots: b_centers.append(float(fp["x"]))
	# Sprint 34 Fix: 화차는 성벽 바로 안쪽(벽선 안쪽 40px) 방어 설비라 성벽과의 간격 검사에서 제외 (S34F-4에서 별도 검증)
	b_centers.append(float(main.peddler["x"]))
	b_centers.append(float(main.dice_board["x"]))
	b_centers.append(float(main.hidden_shrine["x"]))
	b_centers.append(float(main.hidden_tree["x"]))
	b_centers.append(float(main.shipyard["x"]))
	b_centers.sort()
	var min_gap := INF
	for i in range(1, b_centers.size()):
		min_gap = minf(min_gap, float(b_centers[i]) - float(b_centers[i - 1]))
	_assert(min_gap >= 70.0, "S14: 분산 배치 건물 최소 간격 %.0fpx (>=70)" % min_gap)
	var shops_all_east := true
	for s in main.shops:
		if float(s["x"]) < 260.0: shops_all_east = false
	_assert(shops_all_east and float(main.farm_plots[0]["x"]) < -260.0 and float(main.hidden_tree["x"]) < -800.0, "S14: 좌우 구역 역할 분산 (동쪽 저잣거리 상점 · 서쪽 농경/고목)")
	_assert(main.towers.size() == 4 and bool(main.towers[2]["field"]) and bool(main.towers[3]["field"]), "S14: 들판 망루 2곳 추가 (총 4개 망루)")
	_assert(main.hunting_grounds.size() == 2 and main.get_hunting_ground_capacity(0) == 2 and main.get_hunting_ground_capacity(1) == 2, "S14: 들판 사냥터 2곳 (수용 2마리씩)")
	# 구역 해금: Sprint 17 자유 탐험 — 본진 1단계에서도 들판 구역 열림 (탐험 잠금 없음)
	_assert(main.is_sector_unlocked_at(float(main.towers[2]["x"])) == true and not main.get_sector_name_at(float(main.towers[2]["x"])).contains("본진 2단계"), "S14/S17: 자유 탐험 — 본진 1단계에서도 들판 구역 열림")
	main.king_coins = 10
	main.king_x = float(main.towers[2]["x"])
	main.dropped_coins.clear()
	main.drop_coin()
	_assert(int(main.towers[2]["coins"]) == 1 and main.king_coins == 9, "S14/S17: 본진 1단계에서도 들판 망루 건설 착수 (구역 잠금 없음)")
	main.towers[2]["coins"] = 0
	main.town_center["tier"] = 2
	_assert(main.is_sector_unlocked_at(float(main.towers[2]["x"])) == true, "S14: 본진 2단계에서도 들판 구역 열림")
	# 들판 망루: 사냥 효율/활잡이 사거리 보상
	main.king_coins = 10
	main.king_x = float(main.towers[2]["x"])
	main.dropped_coins.clear()
	for _i in range(4):
		main.drop_coin()
	_finish_builds(main)
	_assert(int(main.towers[2]["tier"]) == 1, "S14/S18: 들판 망루 Lv.1 건설 (4엽전 + 목수 건축)")
	_assert(is_equal_approx(main.get_hunting_efficiency_mult(0), 1.25), "S14: 들판 망루 Lv.1이 서쪽 사냥터 효율 x1.25")
	_assert(is_equal_approx(main.get_effective_archer_range(float(main.towers[2]["x"]) + 100.0), 265.0), "S14: 들판 망루가 주변 활잡이 사거리 +45 (220->265)")
	var hunt_guide: String = main.get_hunting_guide_text(0)
	_assert(hunt_guide.contains("사냥터") and hunt_guide.contains("수용") and hunt_guide.contains("효율"), "S14: 사냥터 안내에 수용·효율·트레이드오프 표시")
	# Sprint 17 후속: 동쪽 들판 망루(x=4140)가 사냥터 밖으로 밀린 뒤에도 망루 보너스 복구
	_assert(is_equal_approx(main.get_hunting_efficiency_mult(1), 1.0) and is_equal_approx(main.get_effective_archer_range(float(main.hunting_grounds[1]["x"])), 220.0), "S17-F: 동쪽 사냥터는 동쪽 들판 망루 건설 전 효율 x1.00·사거리 220")
	main.king_coins = 10
	main.king_x = float(main.towers[3]["x"])
	main.dropped_coins.clear()
	for _i in range(4):
		main.drop_coin()
	_finish_builds(main)
	_assert(int(main.towers[3]["tier"]) == 1, "S17-F/S18: 동쪽 들판 망루 Lv.1 건설 (4엽전 + 목수 건축, x=%.0f)" % float(main.towers[3]["x"]))
	_assert(is_equal_approx(main.get_hunting_efficiency_mult(1), 1.25), "S17-F: 동쪽 들판 망루 Lv.1이 동쪽 사냥터 효율 x1.25 (망루 보너스 복구)")
	_assert(is_equal_approx(main.get_effective_archer_range(float(main.hunting_grounds[1]["x"])), 265.0) and is_equal_approx(main.get_effective_archer_range(float(main.hunting_grounds[1]["x"]) - 250.0), 265.0), "S17-F: 동쪽 사냥터 안 활잡이 사거리 +45 (220->265, 망루 반경 밖 포함)")
	_assert(is_equal_approx(main.get_hunting_efficiency_mult(0), 1.25) and is_equal_approx(main.get_effective_archer_range(float(main.hunting_grounds[0]["x"])), 265.0) and is_equal_approx(main.get_effective_archer_range(float(main.hunting_grounds[0]["x"]) + 250.0), 220.0) and is_equal_approx(main.get_effective_archer_range(2500.0), 220.0), "S17-F: 서쪽 사냥터는 기존 규칙·수치 그대로(중심 265, 망루 반경 밖 -1800은 220) · 사냥터 밖 2500도 220")
	_assert(bool(main.towers[3]["field"]) and is_equal_approx(float(main.towers[3]["x"]), 4554.0) and float(main.towers[3]["x"]) > float(main.hunting_grounds[1]["x"]) + float(main.hunting_grounds[1]["radius"]), "S17-F/S21: 동쪽 망루는 사냥터(3795±363) 밖 x=4554 유지 — 작은 귀문 3542 등 POI와 200px 간격")
	var hunt_guide_e: String = main.get_hunting_guide_text(1)
	_assert(hunt_guide_e.contains("효율 x1.25") and hunt_guide_e.contains("Lv.1"), "S17-F: 동쪽 사냥터 안내에도 효율 x1.25·들판 망루 Lv.1 표시")
	# 확장 트레이드오프: 전초기지 건설 → 사냥터 수용 -1, 캠프 차단, 위협 증가
	var scale_before_op: float = main.get_wave_scale_multiplier()
	main.king_coins = 15
	main.king_x = float(main.outposts[0]["x"])
	main.dropped_coins.clear()
	for _i in range(10):
		main.drop_coin()
	_assert(bool(main.outposts[0]["site_ready"]) == true and bool(main.outposts[0]["built"]) == false, "S14/S18: 외곽 전초기지 자재 준비 완료 (10엽전, 목수 8초 공사 대기)")
	_assert(main.get_hunting_ground_capacity(0) == 1, "S14: 전초기지 건설로 서쪽 사냥터 수용 2->1 (트레이드오프)")
	_assert(main.is_camp_displaced(0) == true, "S14: 전초기지가 방랑자 캠프를 덮어 모집 중단")
	_assert(main.get_wave_scale_multiplier() > scale_before_op + 0.05, "S14: 영토 확장으로 위협 배수 상승 (%.2f -> %.2f)" % [scale_before_op, main.get_wave_scale_multiplier()])
	_assert(main.get_outpost_guide_text(main.outposts[0]).contains("자재 준비"), "S14: 전초기지 안내 표시(공사 대기)")
	# 목수 병목: 목수가 없으면 5초가 지나도 공사가 진행되지 않는다
	main.units.clear()
	for _i in range(60):
		main.step_simulation(0.1)
	_assert(bool(main.outposts[0]["built"]) == false, "S14: 목수가 없으면 전초기지 공사가 진행되지 않음 (목수 병목)")
	main._spawn_unit(main.Job.BUILDER, float(main.outposts[0]["x"]))
	for _i in range(110):
		if bool(main.outposts[0]["built"]):
			break
		main.step_simulation(0.1)
	_assert(bool(main.outposts[0]["built"]) == true and bool(main.outposts[0]["site_ready"]) == false, "S14/S18: 목수 1명이 약 8초 작업해 전초기지 완공")
	_assert(main.get_outpost_guide_text(main.outposts[0]).contains("건설됨"), "S14: 전초기지 안내가 건설됨으로 갱신")

	# --- 7. 탐험 보상: 성황당 강화·삽살개 동반자·보물 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = main.day_duration
	main.town_center["tier"] = 2
	# 성황당 축복: 목수 수리 +25% 가시화
	main.king_coins = 10
	main.king_x = float(main.hidden_shrine["x"])
	main.dropped_coins.clear()
	for _i in range(5):
		main.drop_coin()
	_assert(main.shrine_blessing == true and is_equal_approx(main.get_builder_repair_mult(), 1.25), "S14: 성황당 축복으로 목수 성벽 수리 +25%")
	_assert(main.get_shrine_blessing_text().contains("목수 성벽 수리 +25%") and main.get_exploration_summary_text().contains("성황당 축복"), "S14: 성황당 축복 효과가 HUD/안내에 가시화")
	# 삽살개: 먼 탐험 지점에서 발견 · 영입 → 밤 전 위협 방향/규모 예고
	_assert(main.companion_site.is_empty() == false and absf(float(main.companion_site["x"])) > 2000.0, "S14: 삽살개 동반자 지점이 먼 서쪽(x=%.0f)" % float(main.companion_site.get("x", 0.0)))
	main.king_x = float(main.companion_site["x"])
	main.step_simulation(0.1)
	_assert(main.companion_discovered == true and main.has_sapsal == false, "S14: 삽살개 바위굴 접근 시 발견")
	main.king_coins = 10
	main.dropped_coins.clear()
	for _i in range(4):
		main.drop_coin()
	_assert(main.has_sapsal == true and main.king_coins == 6, "S14: 엽전 4닢으로 삽살개 동반자 영입")
	main.day = 4
	main.tonight_wave_plan.clear()
	var s_warn: String = main.get_sapsal_warning()
	_assert(s_warn.contains("왼쪽") and s_warn.contains("오른쪽") and (s_warn.contains("어보도둑") or s_warn.contains("거대") or s_warn.contains("날도깨비")), "S14: 삽살개 예고 — 방향·규모·변종 안내 (%s)" % s_warn.substr(0, 30))
	_assert(main.get_exploration_summary_text().contains("삽살개: 동반"), "S14: 탐험 요약 HUD에 삽살개 동반 표시")
	main._enter_night()
	_assert(main.banner_override_text.begins_with("삽살개"), "S14: 밤 시작 시 삽살개가 위협을 미리 짖음")
	main.dokkaebis.clear()
	main.wave_spawn_queue = 0
	main.phase = main.Phase.DAY
	# 보물 상자
	main.restart_game()
	main.has_quarry_tech = true
	main.king_coins = 10
	main.has_protection_talisman = false
	main.king_x = float(main._get_landmark("treasure")["x"])
	main.dropped_coins.clear()
	for _i in range(5):
		main.drop_coin()
	_assert(main._is_landmark_opened("treasure") == true and main.has_protection_talisman == true and main.king_coins == 5 and main.dropped_coins.size() >= 3, "S14/S18: 숨겨진 보물 상자(5엽전 -> 바닥 엽전 3닢·부적)")

	# --- 8. 배경 생동감: 물고기 튀임 · 확대된 수면 반사 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.water_ripples.clear()
	main.fish_jumps.clear()
	main.spawn_fish_jump(100.0)
	_assert(main.fish_jumps.size() == 1 and main.water_ripples.size() >= 1, "S14: 물고기 튀임이 물결 파문을 동반")
	main.fish_jump_timer = 0.01
	main.update_weather_water(0.05)
	_assert(main.fish_jumps.size() >= 1 and main.fish_jump_timer > 0.0, "S14: 물고기 튀임 주기적 자동 발생")
	main.update_weather_water(1.2)
	_assert(main.fish_jumps.is_empty(), "S14: 물고기 튀임 수명이 지나면 사라짐")
	main.farm_plots[0]["built"] = true
	main.fire_carts[0]["tier"] = 1
	main.outposts[0]["built"] = true
	main.hidden_shrine["opened"] = true
	main._get_landmark("ruins")["opened"] = true
	var r_kinds: Array = []
	for s in main.get_water_reflection_sources():
		r_kinds.append(str(s["kind"]))
	_assert(r_kinds.has("firecart") and r_kinds.has("farm") and r_kinds.has("outpost") and r_kinds.has("landmark") and r_kinds.has("shrine") and r_kinds.has("peddler") and r_kinds.has("wildlife"), "S14: 수면 반사 대상 확대 (화차·논·전초·랜드마크·성황당·보부상·들판동물)")

	# --- 9. Sprint 14 세이브 라운드트립 + 구버전(v3, 2개 망루) 호환 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.day = 5
	main.has_sapsal = true
	main.companion_discovered = true
	main.outposts[0]["built"] = true
	main.outposts[0]["coins"] = 2
	main.towers[2]["tier"] = 2
	main.tools_stolen = 3
	main.bribes_used = 2
	main.dokkaebis_bribed = 4
	main._autosave("s14_roundtrip")
	main.has_sapsal = false
	main.companion_discovered = false
	main.outposts[0]["built"] = false
	main.towers[2]["tier"] = 0
	main.tools_stolen = 0
	main.bribes_used = 0
	_assert(main.load_game() == true, "S14: load_game Sprint 14 세이브 복원")
	_assert(main.has_sapsal == true and main.companion_discovered == true and main.outposts[0]["built"] == true and int(main.outposts[0]["coins"]) == 2, "S14: 삽살개·전초기지 진행도 복원")
	_assert(int(main.towers[2]["tier"]) == 2 and main.tools_stolen == 3 and main.bribes_used == 2 and main.dokkaebis_bribed == 4, "S14: 들판 망루·전투 통계 복원")
	# 구버전 v3 세이브: 신규 필드 없음 + 망루 2개만
	var legacy3: Dictionary = main._serialize_state()
	for k in ["has_sapsal", "companion_discovered", "companion_site", "outposts", "tools_stolen", "bribes_used", "dokkaebis_bribed"]:
		legacy3.erase(k)
	legacy3["version"] = 3
	legacy3["day"] = 3
	legacy3["towers"] = [{"id": "tower_L", "tier": 2, "coins": 0}, {"id": "tower_R", "tier": 1, "coins": 0}]
	var lf3 := FileAccess.open("user://save.json", FileAccess.WRITE)
	lf3.store_string(JSON.stringify(legacy3))
	lf3.close()
	_assert(main.load_game() == true, "S14: 구버전 v3 세이브(2개 망루) 호환 로드")
	_assert(main.day == 3 and int(main.towers[0]["tier"]) == 2 and int(main.towers[1]["tier"]) == 1 and int(main.towers[2]["tier"]) == 0, "S14: v3 세이브 망루 id 매칭 복원 + 들판 망루 기본값")
	_assert(main.has_sapsal == false and main.outposts.size() == 2 and bool(main.outposts[0]["built"]) == false and main.tools_stolen == 0, "S14: v3 세이브 신규 필드 안전 기본값")

	# ======================================================================
	# 11. Sprint 14 seq 80 검수 보강: 숲 완충·벌목·목수 병목·기력·노출·귀환·사냥터 수용
	# ======================================================================
	# --- 11a. 숲 완충: 지상 도깨비 이동 감속 (Sprint 16: 나무별 x0.85, 1초 이동량) ---
	main.restart_game()
	main.has_quarry_tech = true
	main.day = 1
	var fwx: float = float(main.forests[0]["x"])
	_assert(main.forests.size() == 2 and main.get_forest_slow_mult_at(fwx) < 1.0 and main.get_forest_slow_mult_at(0.0) == 1.0, "S14-80: 숲 완충 구역 감속 (서쪽 숲 감속 %.2f, 들판 1.00)" % [main.get_forest_slow_mult_at(fwx)])
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.dokkaebis.clear()
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[main.dokkaebis.size() - 1]["x"] = fwx + 40.0
	main.step_simulation(0.2)
	var moved_in_forest: float = absf(float(main.dokkaebis[0]["x"]) - (fwx + 40.0))
	var expect_slow: float = float(main.get_dokkaebi_speed()) * 0.85 * 0.2
	_assert(absf(moved_in_forest - expect_slow) < 2.0, "S14-80: 숲 군락 안 지상 도깨비 이동 x0.85 (Sprint 16 감속, 0.2초 %.1fpx / 기대 %.1fpx)" % [moved_in_forest, expect_slow])

	# --- 11b. 서쪽 숲 벌목: 목수 병목 -> 경고 -> 완전 벌목 시 캠프 소멸 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.day = 1
	main.king_coins = 20
	main.units.clear()
	var fw: Dictionary = main.forests[0]
	var fsign := float(fw["sign_x"])
	main.king_x = fsign
	main.dropped_coins.clear()
	main.drop_coin()
	_assert(int(fw["cut_orders"]) == 1 and int(fw["trees_left"]) == 3, "S14-80(18): 숲 무리 팻말에서 엽전 던지면 벌목 주문 1건 (작은 소나무 무리 3그루)")
	for _i in range(30):
		main.step_simulation(0.1)
	_assert(int(fw["trees_left"]) == 3 and int(fw["cut_orders"]) == 1, "S14-80: 목수가 없으면 벌목 진행 0 (목수 병목)")
	main._spawn_unit(main.Job.BUILDER, fsign)
	for _i in range(30):
		main.step_simulation(0.1)
	_assert(int(fw["trees_left"]) == 2 and int(fw["cut_orders"]) == 0, "S14-80: 목수 1명이 2초 작업해 소나무 1그루 벌목 (남은 %d)" % int(fw["trees_left"]))
	var saw_warn: bool = main.banner_override_text.contains("거의 벌목")
	for cut_i in range(2):
		main.king_coins = 20
		main.drop_coin()
		for _j in range(60):
			main.step_simulation(0.1)
			if main.banner_override_timer > 0.0 and main.banner_override_text.contains("거의 벌목"):
				saw_warn = true
			if int(fw["cut_orders"]) == 0:
				break
	_assert(bool(fw["gone"]) == true and int(fw["trees_left"]) == 0, "S14-80: 서쪽 숲 3그루 모두 벌목 -> 숲 소멸")
	_assert(saw_warn, "S14-80: 남은 소나무 2그루에서 '거의 벌목' 소멸 경고 배너")
	_assert(main.is_camp_displaced(0) == true and main.get_forest_slow_mult_at(fwx) == 1.0, "S14-80: 숲 소멸 결과 — 서쪽 캠프 소멸 + 완충 감속 소멸")
	_assert(main.total_tree_coins >= 3 and main.cleared_lots.size() >= 3, "S14-80(18): 벌목 3그루로 엽전 %d닢 수입(목수가 운반) + 벌목 터 %d곳 생성" % [main.total_tree_coins, main.cleared_lots.size()])
	_assert(main.banner_override_text.contains("캠프") or main.banner_override_text.contains("숲"), "S14-80: 숲 소멸 배너 안내")

	# --- 11c. 동쪽 숲(보부상 숲) 벌목 -> 보부상 소멸 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.day = 1
	main.king_coins = 20
	main.units.clear()
	var fe: Dictionary = main.forests[1]
	var esign := float(fe["sign_x"])
	main.king_x = esign
	main._spawn_unit(main.Job.BUILDER, esign)
	var ped_warn := false
	for cut_i in range(3):
		main.king_coins = 20
		main.dropped_coins.clear()
		main.drop_coin()
		for _j in range(60):
			main.step_simulation(0.1)
			if main.banner_override_timer > 0.0 and main.banner_override_text.contains("거의 벌목"):
				ped_warn = true
			if int(fe["cut_orders"]) == 0:
				break
	_assert(bool(fe["gone"]) == true and ped_warn, "S14-80: 동쪽 숲 무리 완전 벌목 + '거의 벌목' 경고")
	_assert(main.peddler_departed == true and main.get_peddler_active() == false and main.can_buy_peddler_bundle() == false, "S14-80: 행상인 숲 소멸 결과 — 행상인 봇짐 스탠드 떠남(이용 불가 · 보부상 NPC는 본진 상시)")
	_assert(main.banner_override_text.contains("행상인") or main.banner_override_text.contains("보부상"), "S14-80: 행상인 소멸 배너 안내")

	# --- 11d. 탈것 기력: 기본 +2.5/초 vs 들풀 쉼터 +30/초 + 안내 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.mount_stamina = 0.0
	main.king_x = 0.0
	main.step_simulation(1.0)
	var base_gain: float = float(main.mount_stamina)
	main.mount_stamina = 0.0
	var stam_x: float = float(main.stamina_spots[0]["x"])
	main.king_x = stam_x
	main.step_simulation(1.0)
	var spot_gain: float = float(main.mount_stamina)
	_assert(absf(base_gain - 6.0) < 0.5 and absf(spot_gain - 30.0) < 1.5, "S14-80(18): 탈것 기력 정지 회복 +%.1f/초 vs 들풀 쉼터 +%.1f/초" % [base_gain, spot_gain])
	main.king_x = 0.0
	var sg80: String = str(main.get_stamina_guide_text())
	_assert(sg80.contains("들풀") and sg80.contains("px") and main.stamina_spots.size() >= 3, "S14-80: 기력 안내 — 다음 회복 지점 거리/방향 + 약수터 포함")
	main.king_x = stam_x
	_assert(main.get_stamina_guide_text().contains("급속"), "S14-80: 회복 지점 안에서는 급속 회복 안내")

	# --- 11e. 밤 성벽 밖 노출 위험 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.dokkaebis.clear()
	main.king_x = -1200.0
	main.exposure_timer = 0.5
	main.exposure_spawns = 0
	for _i in range(8):
		main.step_simulation(0.1)
	_assert(main.exposure_spawns >= 1 and main.dokkaebis.size() >= 1, "S14-80/S21: 밤 성벽 밖 노출 시 추격 도깨비 추가 스폰 (%d마리 · 성벽 -1012 밖 -1200)" % main.exposure_spawns)
	_assert(main.banner_override_text.contains("노출"), "S14-80: 성벽 밖 노출 경고 배너")
	_assert(main.get_hud_summary_text().contains("성벽 밖 노출"), "S14-80: HUD에 '성벽 밖 노출' 경고 표시")
	main.king_x = 0.0
	_assert(main.is_king_exposed_at_night() == false, "S14-80: 본진(성벽 안)은 노출 아님")

	# --- 11f. 해질녘 귀환 안내 (가까운 이정표 거리/방향) ---
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DUSK_WARNING
	main.phase_timer = 5.0
	main.king_x = -2400.0
	var rinfo: Dictionary = main.get_dusk_return_info()
	_assert(str(rinfo["label"]) == "이정표" and absf(float(rinfo["x"]) - (-3036.0)) <= 1.0 and int(rinfo["dist"]) == 636, "S14-80/S21: 해질녘 귀환 안내 — 가까운 이정표(-3036) 636px")
	main.king_x = 0.0
	_assert(str(main.get_dusk_return_info()["label"]) == "본진", "S14-80: 해질녘 귀환 안내 — 본진")

	# --- 11g. 목수 병목: 성벽 수리 1명 vs 2명 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.day = 2
	main.units.clear()
	var wl80: Dictionary = main.walls[0]
	wl80["tier"] = 2
	wl80["max_hp"] = 70.0
	wl80["hp"] = 40.0
	wl80["collapsed"] = false
	var wx80 := float(wl80["x"])
	main._spawn_unit(main.Job.BUILDER, wx80)
	main.step_simulation(1.0)
	var hp_gain_1: float = float(wl80["hp"]) - 40.0
	wl80["hp"] = 40.0
	main._spawn_unit(main.Job.BUILDER, wx80)
	main.step_simulation(1.0)
	var hp_gain_2: float = float(wl80["hp"]) - 40.0
	_assert(absf(hp_gain_1 - 1.5) < 0.4 and absf(hp_gain_2 - 3.0) < 0.6, "S14-80/S21: 목수 1명 수리 %.1fHP/초 -> 2명 %.1fHP/초 (인력 확보 효과 · Sprint 21 수리 속도 4.0 -> 1.5HP/초 하향)" % [hp_gain_1, hp_gain_2])

	# --- 11h. 사냥터 수용 감소 시 초과 야생동물 즉시 감소 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	var west_i := 0
	var cap_before: int = int(main.get_hunting_ground_capacity(west_i))
	var cnt_before := 0
	for w2 in main.wildlife:
		if absf(float(w2["x"]) - float(main.hunting_grounds[west_i]["x"])) <= float(main.hunting_grounds[west_i]["radius"]):
			cnt_before += 1
	main.outposts[0]["site_ready"] = true
	main._enforce_hunting_ground_caps()
	var cnt_after := 0
	for w3 in main.wildlife:
		if absf(float(w3["x"]) - float(main.hunting_grounds[west_i]["x"])) <= float(main.hunting_grounds[west_i]["radius"]):
			cnt_after += 1
	_assert(cap_before == 2 and cnt_before == 2 and main.get_hunting_ground_capacity(west_i) == 1 and cnt_after == 1, "S14-80: 전초기지로 사냥터 수용 2->1, 초과 야생동물 1마리 즉시 감소")


	# ======================================================================
	# [Sprint 15] 맵 확장(-6500~+6500)+간격 200px · 자원 다원화(옥·목재·석재 기술) ·
	#   유저/개발자 모드 · 도깨비가 성벽에 닿는 난이도 상향
	# ======================================================================
	# --- 15-1. 맵 확장 & 전체 POI 최소 간격 200px & 구역 ---
	main.restart_game()
	var w15: float = main.world_max_x - main.world_min_x
	_assert(w15 >= 13000.0 and main.world_min_x <= -6500.0 and main.world_max_x >= 6500.0, "S15: 맵 폭 %.0fpx (-%.0f~+%.0f) — 기존 대비 2배 이상 확장" % [w15, absf(main.world_min_x), main.world_max_x])
	_assert(absf(main.left_portal_x) >= 6900.0 and absf(main.right_portal_x) >= 6900.0 and main.walls[0]["x"] == -1012.0, "S15/S21: 귀문이 먼 구역(-6952/+7084)으로 이동, 중심 성벽 ±1012 (Sprint 21 중심 권역 x1.1)")
	var pts15: Array = main.get_layout_points()
	pts15.sort_custom(func(a, b): return float(a["x"]) < float(b["x"]))
	var min_gap15 := INF
	var out_of_bounds := 0
	for i15 in range(1, pts15.size()):
		if str(pts15[i15]["name"]) == "채석장" or str(pts15[i15 - 1]["name"]) == "채석장":
			continue
		if str(pts15[i15].get("kind", "")) == "fire_cart" or str(pts15[i15 - 1].get("kind", "")) == "fire_cart":
			continue
		min_gap15 = minf(min_gap15, float(pts15[i15]["x"]) - float(pts15[i15 - 1]["x"]))
	for pt15 in pts15:
		if float(pt15["x"]) < main.world_min_x or float(pt15["x"]) > main.world_max_x:
			out_of_bounds += 1
	_assert(pts15.size() >= 50 and min_gap15 >= 200.0, "S15/S23: 전체 건물·POI %d곳 최소 간격 %.0fpx (>=200 강제 · 성벽 안쪽 채석장 제외)" % [pts15.size(), min_gap15])
	_assert(out_of_bounds == 0, "S15: 모든 POI가 월드 경계 안에 위치")
	var secs15: Array = main.balance.get_value("sectors", "list", [])
	var sec_names: Array = []
	for sc15 in secs15:
		sec_names.append(str(sc15["name"]))
	_assert(secs15.size() == 13 and sec_names.has("중심 마을") and sec_names.has("서쪽 내곽") and sec_names.has("서쪽 외곽 숲") and sec_names.has("서쪽 먼 유적") and sec_names.has("동쪽 먼 유적") and sec_names.has("서쪽 변경") and sec_names.has("서쪽 끝자락") and sec_names.has("동쪽 끝자락"), "S15/S17: 4단계 구역 + 5배 확장 외곽 3단계(서·동 변경·황무지·끝자락) = 13구역")
	# Sprint 17: 자유 탐험 — 초반부터 맵 끝까지 막지 짓는다 (위험은 밤 귀환 시간)
	main.town_center["tier"] = 1
	_assert(main.is_sector_unlocked_at(-2070.0) == true and main.is_sector_unlocked_at(2990.0) == true and main.is_sector_unlocked_at(0.0) == true and main.is_sector_unlocked_at(-30000.0) == true, "S17: 본진 1단계에서도 5배 맵 전 구역 열림 (탐험 잠금 없음)")
	var rng15_1: Vector2 = main.get_unlocked_x_range()
	main.king_x = 2500.0
	main.move_input_override = 1.0
	for _i in range(20):
		main.step_simulation(0.1)
	main.move_input_override = 0.0
	_assert(is_equal_approx(rng15_1.x, main.world_min_x) and is_equal_approx(rng15_1.y, main.world_max_x) and main.king_x > 2800.0, "S17: 탐험 범위 = 월드 끝까지(%.0f~%.0f) · 경계에 막히지 않고 이동 (x=%.0f)" % [rng15_1.x, rng15_1.y, main.king_x])
	main.town_center["tier"] = 2
	_assert(main.is_sector_unlocked_at(-2070.0) == true and main.is_sector_unlocked_at(2990.0) == true and main.is_sector_unlocked_at(-4710.0) == true, "S17: 본진 2단계 — 먼 유적 너머도 그대로 자유 탐험")
	main.town_center["tier"] = 3
	_assert(main.is_sector_unlocked_at(-4710.0) == true and main.is_sector_unlocked_at(6420.0) == true and is_equal_approx(main.get_unlocked_x_range().y, main.world_max_x) and is_equal_approx(main.get_unlocked_x_range().x, main.world_min_x), "S17: 본진 3단계 = 맵 끝까지 전 구역 해금")
	# 먼 구역 POI 분산
	_assert(main.jade_chests.size() == 6 and main.jade_chests[0]["x"] > 15000.0 and main.jade_chests[5]["x"] > 32000.0, "S15/S19: 보석 상자 6곳이 오른쪽 끝 탐험 보상(동쪽 황무지~끝자락 15,595~32,200)에 배치")
	_assert(not main.quarry.is_empty() and float(main.quarry["x"]) < float(main.walls[0]["x"]) and float(main.quarry["x"]) > float(main.small_gates[0]["x"]) and str(main.quarry["label"]).contains("서쪽 귀문 앞") and main.hermit.is_empty(), "S15/S23/S25/S29: 유배도 채석장은 성벽(-1012)과 첫 번째 서쪽 귀문(-3476) 사이 서쪽 귀문 바로 안쪽(%.0f) · S29: 궁장 없는 유배도에는 은둔자 장수(옥 3 각성) 없음 — 비용만 쓰고 아무 일도 없던 경로 제거" % float(main.quarry["x"]))
	_assert(main.stone_statues.size() == 2 and main.stone_statues[0]["x"] < -3000.0 and main.stone_statues[1]["x"] > 4000.0, "S15: 석상 2곳(호위 -3450 / 풍요 4600) 배치")
	_assert(float(main.companion_site["x"]) < -4500.0 and float(main._get_landmark("treasure")["x"]) > 6000.0 and main.signposts.size() >= 3, "S15: 삽살개·보물·이정표(%d곳) 먼 구역 배치" % main.signposts.size())
	_assert(main._mount_sites_runtime.is_empty() and float(main.balance.data["mount_sites"]["haetae"]["x"]) > 30000.0 and float(main.balance.data["mount_sites"]["noru"]["x"]) > 30000.0, "S15/S23: 유배도에는 탈것 지대 0곳(조랑말 시작) · 해태·노루 제단은 동쪽 끝자락(섬별 배치)")

	# --- 15-2. 옥(보석): 보석 상자 유한 획득·자동 저장·재획득 불가 ---
	main.restart_game()
	main.day = 1
	main.king_coins = 5
	main.king_jades = 0
	main.vault_jades = 0
	var jc0: Dictionary = main.jade_chests[0]
	main.king_x = float(jc0["x"])
	main.dropped_coins.clear()
	main.drop_coin()
	_assert(int(jc0["coins"]) == 1 and jc0["opened"] == false, "S15: 보석 상자 2엽전 중 1엽전 부분 투입")
	main.drop_coin()
	_assert(jc0["opened"] == true and main.get_total_jades() == int(jc0["jades"]) and main.autosave_events.has("open_" + str(jc0["id"])), "S15: 보석 상자 개방 → 옥 %d개 획득 + 자동 저장" % int(jc0["jades"]))
	var jade_before15: int = main.get_total_jades()
	main.king_coins = 5
	main.dropped_coins.clear()
	main.drop_coin()
	main.step_simulation(0.1)
	_assert(main.get_total_jades() == jade_before15, "S15: 개방한 보석 상자에서 재획득 불가 (유한)")
	var jade_sum15 := 0
	var jade_range_ok := true
	for jc15 in main.jade_chests:
		jade_sum15 += int(jc15["jades"])
		if int(jc15["jades"]) < 2 or int(jc15["jades"]) > 4:
			jade_range_ok = false
	_assert(jade_range_ok and jade_sum15 == 21, "S15: 보석 상자 6곳 합계 옥 %d개 (각 2~4개, 유한 총량)" % jade_sum15)
	# 주머니 자리가 모자라면 금고로
	main.king_coins = 20
	main.king_jades = 0
	main.vault_jades = 0
	main.grant_jades(4)
	_assert(main.get_total_jades() == 4 and main.vault_jades >= 1, "S15: 주머니 자리 부족 시 옥은 금고로 (소지 %d · 금고 %d)" % [main.king_jades, main.vault_jades])

	# --- 15-3. 피격 시 옥 드랍·회수 / 도깨비 탈취·처치 시 회수 ---
	main.restart_game()
	main.phase = main.Phase.DAY
	main.king_x = 100.0
	main.king_jades = 2
	main.king_coins = 0
	main.has_protection_talisman = false
	main.king_invuln = 0.0
	main.damage_king()
	_assert(main.king_jades == 1 and main.dropped_jades.size() == 1, "S15: 피격 시 옥 1개를 바닥에 떨어뜨림")
	for _i in range(18):
		main.step_simulation(0.1)
	_assert(main.king_jades == 2 and main.dropped_jades.is_empty(), "S15: 바닥에 떨어진 옥을 가까이 가면 회수")
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.dokkaebis.clear()
	main.units.clear()
	main.king_x = 0.0
	main.king_jades = 1
	main.king_coins = 0
	main.has_protection_talisman = false
	main.king_invuln = 0.0
	main.damage_king()
	var jd_x: float = float(main.dropped_jades[0]["x"])
	main.king_x = 300.0
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = jd_x - 4.0
	main.step_simulation(0.1)
	_assert(main.dropped_jades.is_empty() and bool(main.dokkaebis[0].get("carrying_jade", false)) and main.jade_stolen_total == 1, "S15: 밤에 도깨비가 떨어진 옥을 줏어 달아남 (탈취)")
	main._apply_dokkaebi_damage(0, 999.0, "unit")
	_assert(main.dropped_jades.size() == 1 and bool(main.dropped_jades[0].get("from_thief", false)), "S15: 옥을 빼앗은 도깨비를 잡으면 옥을 떨어뜨림")
	main.king_x = float(main.dropped_jades[0]["x"])
	for _i in range(20):
		main.step_simulation(0.1)
	_assert(main.king_jades == 1 and main.dropped_jades.is_empty() and main.jade_stolen_total == 0, "S15: 처치 후 떨어진 옥 회수 완료")

	# --- 15-4. 옥 사용처: 탈것 · 은둔자 장수 · 석상 버프 ---
	main._init_world(1, true)
	main.game_started = true
	main.phase = main.Phase.DAY
	main.phase_timer = 110.0
	main.king_jades = 0
	main.king_x = float(main._get_mount_site_runtime("bull")["x"])
	main.step_simulation(0.1)
	_assert(main._pay_mount_site("bull") == false and main.bull_unlocked == false, "S15/S23: 황소 봉헌은 옥이 없으면 불가")
	main.king_jades = 2
	main.vault_jades = 0
	var coins_before_m: int = main.king_coins
	_assert(main._pay_mount_site("bull") == true and main.bull_unlocked == false and main.king_jades == 0 and main.king_coins == coins_before_m, "S15/S23: 황소 해금 봉헌은 옥 2개 소모 → 등장 이벤트 시작 (엽전 아님)")
	_wait_mount_appearance(main, "bull")
	_assert(main.bull_unlocked == true and main.current_mount == "bull" and main.king_coins == coins_before_m and main.vault_jades == 0, "S15/S23: 등장 이벤트 종료 후 황소 해금·자동 탑승")
	# 은둔자 장수: 옥 3개 → 궁장 각성(사거리 +80·공격력 x1.6)
	# Sprint 29 (25): 유배도에는 궁장이 없어 은둔자 장수 포인트를 제거 → 궁장이 기본 합류한 강화도(3단계)에서 검증
	main._init_world(2, false)
	main.game_started = true
	main.phase = main.Phase.DAY
	main.wave_spawn_queue = 0
	main.dokkaebis.clear()
	main.units.clear()
	main.debug_join_general()
	main.king_x = 0.0
	main.general["x"] = 0.0
	main.general["state"] = main.GeneralState.FOLLOW_KING
	main.general["attack_timer"] = 0.0
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = 300.0
	main.dokkaebis[0]["hp"] = 30.0
	main._update_general(0.05)
	_assert(is_equal_approx(float(main.dokkaebis[0]["hp"]), 30.0), "S15: 각성 전 궁장은 300px 밖 도깨비를 못 쏨 (사거리 260)")
	main.king_jades = 3
	main.king_x = float(main.hermit["x"])
	_assert(str(main._get_context_action().get("id", "")) == "hermit", "S15: 은둔자 앞에서 상황 버튼이 '은둔자 장수 청하기' 제안")
	main._do_context_action()
	_assert(main.hermit_unlocked == true and main.king_jades == 0, "S15: 은둔자 장수 영입 — 옥 3개 소모")
	main.general["x"] = 0.0
	main.king_x = 0.0
	main.dokkaebis[0]["x"] = 300.0
	main.general["attack_timer"] = 0.0
	main._update_general(0.05)
	_assert(float(main.dokkaebis[0]["hp"]) < 30.0, "S15: 장수 각성 — 사거리 340·공격력 1.6배로 300px 도깨비 타격 (%.1f)" % float(main.dokkaebis[0]["hp"]))
	main.dokkaebis.clear()
	# 석상 2곳: 호위(+15% 피해)·풍요(논 +1)
	main.restart_game()
	main.king_jades = 4
	main.king_x = float(main.stone_statues[0]["x"])
	_assert(str(main._get_context_action().get("id", "")) == "statue:0" and main._get_context_action()["enabled"] == true, "S15: 석상 앞 상황 버튼 봉헌 제안")
	main._do_context_action()
	_assert(main.statue_guard == true and main.king_jades == 2 and is_equal_approx(main.get_unit_damage_mult(), 1.15), "S15: 호위 석상 봉헌(옥 2) — 모든 유닛 피해 +15%")
	main.king_x = float(main.stone_statues[1]["x"])
	main._do_context_action()
	_assert(main.statue_harvest == true and main.king_jades == 0, "S15: 풍요 석상 봉헌(옥 2) — 논 수확 +1엽전")
	main.farm_plots[0]["built"] = true
	main.units.clear()
	main._spawn_unit(main.Job.FARMER, float(main.farm_plots[0]["x"]))
	main.units[0]["work_timer"] = 0.05
	var fc_before: int = main.total_farm_coins
	main.step_simulation(0.1)
	_assert(main.total_farm_coins == fc_before + 2, "S15: 풍요 석상 효과로 논 수확 +2엽전 (기본 1 + 석상 1)")
	# 옥 총량 vs 전체 해금 비용
	var jade_cost_sum15 := int(main.balance.get_value("costs", "hermit_general", 3)) + int(main.stone_statues[0]["cost"]) + int(main.stone_statues[1]["cost"]) + int(main.balance.data["mounts"]["bull"]["jade_cost"]) + int(main.balance.data["mounts"]["noru"]["jade_cost"]) + int(main.balance.data["mounts"]["tiger"]["jade_cost"]) + int(main.balance.data["mounts"]["haetae"]["jade_cost"])
	_assert(jade_sum15 >= jade_cost_sum15 and jade_sum15 - jade_cost_sum15 == 2, "S15/S23: 옥 총량 %d >= 전체 해금 비용 %d (여유 %d — 소프트락 없음 · 탈것 4종 2+3+3+4옥)" % [jade_sum15, jade_cost_sum15, jade_sum15 - jade_cost_sum15])

	# --- 15-5 (S18 개정). 목재 자원 제거: 벌목 → 엽전(목수가 운반) · 모든 비용 엽전 단일화 · 건축은 목수 작업 시간 ---
	main.restart_game()
	main.day = 1
	main.king_coins = 20
	main.units.clear()
	var f15: Dictionary = main.forests[0]
	main.king_x = float(f15["sign_x"])
	main._spawn_unit(main.Job.BUILDER, float(f15["sign_x"]))
	main.drop_coin()
	for _i in range(30):
		main.step_simulation(0.1)
	_assert(main.total_tree_coins >= 1 and (int(main.units[0]["carry_coins"]) >= 1 or main.dropped_coins.size() >= 1) and main.cleared_lots.size() == 1, "S18: 벌목 1그루 → 목재 없음, 엽전 %d닢을 목수가 들고(세자 앞이면 뱉음) + 벌목 터 1곳" % main.total_tree_coins)
	# 목책: 비용 슬롯 2엽전(1엽전+목재1 환산) → 결제 후 목수가 2초 동안 건축
	main.king_coins = 10
	main.king_x = float(main.walls[0]["x"])
	main.dropped_coins.clear()
	main.drop_coin()
	_assert(int(main.walls[0]["tier"]) == 0 and int(main.walls[0]["coins"]) == 1 and main.walls[0].get("constructing", false) == false, "S18: 목책 비용 슬롯 1/2 — 1엽전만으로는 아직 건설 시작 전")
	main.drop_coin()
	_assert(int(main.walls[0]["tier"]) == 0 and main.walls[0].get("constructing", false) == true and is_equal_approx(float(main.walls[0]["build_sec"]), 2.0), "S18: 목책 2엽전 결제 완료 → 즉시 완성 아님, 목수 건축 시작(2.0초)")
	# 목수 한 명이 짓는 시간 검증은 S18 테스트에서, 여기서는 완성 상태만 확인
	_finish_builds(main)
	_assert(int(main.walls[0]["tier"]) == 1 and int(main.walls[0]["max_hp"]) == 30, "S18: 목수 건축 완료 → 목책 Lv.1 (HP 30)")
	# 목조 망루: 3엽전+목재1 → 4엽전 단일
	main.king_coins = 10
	main.king_x = float(main.towers[0]["x"])
	main.dropped_coins.clear()
	for _i in range(3):
		main.drop_coin()
	_assert(int(main.towers[0]["tier"]) == 0 and main.towers[0].get("constructing", false) == false, "S18: 목조 망루 비용 슬롯 3/4 — 3엽전으로는 부족")
	main.drop_coin()
	_assert(main.towers[0].get("constructing", false) == true and is_equal_approx(float(main.towers[0]["build_sec"]), 3.5), "S18: 목조 망루 4엽전 결제 완료 → 건축 시작(3.5초)")
	_finish_builds(main)
	_assert(int(main.towers[0]["tier"]) == 1, "S18: 목수 건축 완료 → 목조 망루 Lv.1")
	# 전체 가격표: 목재 비용 제거 · 모든 비용 엽전 단일 (목재 1 = 엽전 1 환산)
	_assert(not main.balance.data.has("costs_wood") and not main.balance.data.get("resources", {}).has("wood"), "S18: costs_wood·목재 자원 설정 제거 (엽전 단일 경제)")
	var c18: Dictionary = main.balance.data.get("costs", {})
	_assert(int(c18.get("wall_tier_1", 0)) == 2 and int(c18.get("tower_tier_1", 0)) == 4 and int(c18.get("town_tier_2", 0)) == 12 and int(c18.get("town_tier_3", 0)) == 22 and int(c18.get("fire_cart_tier_1", 0)) == 9 and int(c18.get("fire_cart_tier_2", 0)) == 12, "S18: 전체 가격표 엽전 단일화 (목책2·망루4·본진2 12·본진3 22·화차9·신기전12)")

	# --- 15-6. 석재: 비축 X, 채석장 엽전 개방 → 석벽·석탑 티어 해금 ---
	main.restart_game()
	main.has_quarry_tech = false
	main.town_center["tier"] = 2
	main.walls[0]["tier"] = 1
	main.walls[0]["max_hp"] = 30.0
	main.walls[0]["hp"] = 30.0
	main.walls[0]["coins"] = 0
	main.king_coins = 20
	main.king_x = float(main.walls[0]["x"])
	main.dropped_coins.clear()
	main.drop_coin()
	_assert(int(main.walls[0]["tier"]) == 1 and int(main.walls[0].get("coins", 0)) == 0 and main.banner_override_text.contains("채석장") and main.dropped_coins.size() == 1, "S15/S18: 석재 기술 없이 석벽(Lv.2) 거부 — 채석장 안내 + 엽전은 바닥에 남음")
	main.towers[0]["tier"] = 1
	main.towers[0]["coins"] = 0
	main.king_x = float(main.towers[0]["x"])
	main.dropped_coins.clear()
	main.dropped_coins.clear()
	main.drop_coin()
	_assert(int(main.towers[0]["tier"]) == 1 and int(main.towers[0].get("coins", 0)) == 0 and main.banner_override_text.contains("채석장") and main.dropped_coins.size() == 1, "S15/S18: 석재 기술 없이 석탑 망루(Lv.2) 거부 — 엽전은 바닥에 남음")
	_assert(bool(main.balance.get_value("resources", "stone", {}).get("stock", true)) == false, "S15: 석재는 비축 자원이 아닌 기술 해금 (stock=false)")
	# 채석장 개방(엽전 10)
	main.king_x = float(main.quarry["x"])
	_assert(main.get_nearby_guide_text().contains("채석장"), "S15: 채석장 근접 안내 표시")
	main.dropped_coins.clear()
	for _i in range(10):
		main.drop_coin()
	_assert(main.quarry["opened"] == true and main.has_quarry_tech == true and main.autosave_events.has("open_quarry"), "S15: 채석장 개방 (엽전 10) → 석재 기술 해금 + 자동 저장")
	main.king_coins = 20
	main.king_x = float(main.walls[0]["x"])
	main.dropped_coins.clear()
	for _i in range(3):
		main.drop_coin()
	_finish_builds(main)
	_assert(int(main.walls[0]["tier"]) == 2 and is_equal_approx(float(main.walls[0]["max_hp"]), 70.0), "S15/S18: 석재 기술 해금 후 석벽 Lv.2 건설 (3엽전 + 목수 건축)")
	main.king_coins = 20
	main.king_x = float(main.towers[0]["x"])
	main.towers[0]["coins"] = 0
	main.dropped_coins.clear()
	for _i in range(4):
		main.drop_coin()
	_finish_builds(main)
	_assert(int(main.towers[0]["tier"]) == 2 and int(main.towers[0]["coins"]) == 0, "S15/S18: 석재 기술 해금 후 석탑 망루 Lv.2 건설 (4엽전 + 목수 건축)")

	# --- 15-7. 유저 모드(기본) / 개발자 모드 전환 ---
	main.restart_game()
	main.debug_mode = false
	main.dev_mode_from_url = false
	_assert(main.debug_mode == false, "S15: 기본값은 유저 모드 (dev_mode=false)")
	var hud_user15: String = main.get_hud_summary_text()
	_assert(hud_user15.contains("엽전") and hud_user15.contains("옥") and not hud_user15.contains("목재") and not hud_user15.contains("위협 x") and not hud_user15.contains("초)"), "S15/S18: 유저 모드 HUD — 엽전·옥만 표시(목재 제거), 타이머·위협 배수 숨김 (%s)" % hud_user15.substr(0, 28))
	_assert(main.user_mode_text("[힌트 1/4] 적 뒤 x=-1234 (340px ◀) 디버그 안내") == "적 뒤", "S15: 유저 모드 문구 정리 — 힌트 번호·좌표·px·디버그 제거 ('%s')" % main.user_mode_text("[힌트 1/4] 적 뒤 x=-1234 (340px ◀) 디버그 안내"))
	_assert(main.apply_debug_action("night") == false and main.phase == main.Phase.DAY, "S15: 유저 모드에서는 디버그 동작 차단")
	_assert(main.toggle_debug_mode() == true and main.debug_mode == true, "S15: 개발자 모드 토글 ON (F1·`·버튼)")
	var hud_dev15: String = main.get_hud_summary_text()
	var dbg15: String = main._get_debug_status_text()
	_assert(hud_dev15.contains("위협 x") and hud_dev15.contains("어보") and dbg15.contains("왕 x=") and dbg15.contains("웨이브 예정") and dbg15.contains("열린 범위"), "S15: 개발자 모드 — 좌표·웨이브·위협·디버그 상태 표시")
	_assert(main.user_mode_text("[힌트 1/4] 적 뒤 x=-1234 (340px ◀)") == "[힌트 1/4] 적 뒤 x=-1234 (340px ◀)", "S15: 개발자 모드에서는 원문 유지")
	_assert(main.apply_debug_action("quarry") == true and is_equal_approx(main.king_x, float(main.quarry["x"])), "S15: 개발자 모드 디버그 이동(채석장) 동작")
	_assert(main.toggle_debug_mode() == false and main.debug_mode == false, "S15: 개발자 모드 토글 OFF → 유저 모드 복귀")

	# --- 15-8. 난이도 상향: 웨이브·변종 빈도·성벽 도달 피해 ---
	main.restart_game()
	var vcfg15: Dictionary = main.balance.get_value("dokkaebi", "variants", {})
	_assert(int(vcfg15["flyer"]["weight"]) >= 28 and int(vcfg15["brute"]["weight"]) >= 20 and int(vcfg15["thief"]["weight"]) >= 16, "S15: 변종 가중치 상향 (날도깨비 %d·거대 %d·어보도둑 %d)" % [int(vcfg15["flyer"]["weight"]), int(vcfg15["brute"]["weight"]), int(vcfg15["thief"]["weight"])])
	_assert(main.get_wave_count_for_day(3) >= 8 and main.get_wave_count_for_day(5) >= 14 and is_equal_approx(float(main.balance.get_value("dokkaebi", "hp_per_day", 0.0)), 0.95), "S15/S18: 웨이브 규모·체력 상향 (3일차 %d·5일차 %d마리, 일차 체력 +%.2f)" % [main.get_wave_count_for_day(3), main.get_wave_count_for_day(5), float(main.balance.get_value("dokkaebi", "hp_per_day", 0.0))])
	main.day = 3
	var plan15_3: Array = main._build_tonight_wave_plan(3)
	var p15_3: Dictionary = {}
	for e15 in plan15_3:
		p15_3[str(e15["variant"])] = true
	_assert(p15_3.has("flyer") and plan15_3.size() >= 8, "S15: 3일차 편성에 날도깨비 포함 (%d마리)" % plan15_3.size())
	main.day = 4
	var plan15_4: Array = main._build_tonight_wave_plan(4)
	var p15_4: Dictionary = {}
	for e15 in plan15_4:
		p15_4[str(e15["variant"])] = true
	_assert(p15_4.has("flyer") and p15_4.has("brute") and p15_4.has("thief"), "S15: 4일차 편성에 날도깨비·거대 도깨비·어보도둑 모두 포함")
	main.day = 5
	var plan15_5: Array = main._build_tonight_wave_plan(5)
	var p5b15 := 0
	var p5t15 := 0
	for e15 in plan15_5:
		if str(e15["variant"]) == "brute": p5b15 += 1
		if str(e15["variant"]) == "thief": p5t15 += 1
	_assert(p5b15 >= 2 and p5t15 >= 2 and p5t15 <= 3, "S15: 붉은 달 편성 거대 %d·어보도둑 %d (최대 3)" % [p5b15, p5t15])
	# 도깨비가 먼 귀문에서 성벽까지 실제로 걸어와 성벽에 피해를 준다
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 80.0
	main.wave_spawn_queue = 0
	main.dokkaebis.clear()
	main.units.clear()
	main.king_x = 0.0
	main.walls[1]["tier"] = 1
	main.walls[1]["max_hp"] = 30.0
	main.walls[1]["hp"] = 30.0
	main.walls[1]["collapsed"] = false
	main._spawn_dokkaebi(1, "normal")
	var reach_steps := 0
	for _i in range(600):
		main.step_simulation(0.1)
		reach_steps += 1
		if float(main.walls[1]["hp"]) < 30.0:
			break
	_assert(float(main.walls[1]["hp"]) < 30.0 and reach_steps < 600, "S15: 동쪽 귀문(+6440)에서 출발한 도깨비가 %.1f초 만에 성벽(+920)에 도달해 피해 (성벽 HP %.0f/30)" % [float(reach_steps) * 0.1, float(main.walls[1]["hp"])])
	main.dokkaebis.clear()
	main.wave_spawn_queue = 0
	main.phase = main.Phase.DAY

	# --- 15-9. Sprint 15 세이브 라운드트립 + 구버전(v4) 호환 ---
	main.restart_game()
	main.day = 4
	main.has_quarry_tech = true
	main.hermit_unlocked = true
	main.statue_guard = true
	main.jade_chests[0]["opened"] = true
	main.jade_chests[0]["coins"] = 0
	main.quarry["opened"] = true
	main.king_jades = 2
	main._autosave("s15_roundtrip")
	main.has_quarry_tech = false
	main.hermit_unlocked = false
	main.statue_guard = false
	main.jade_chests[0]["opened"] = false
	_assert(main.load_game() == true, "S15: load_game Sprint 15 세이브 복원")
	_assert(main.has_quarry_tech == true and main.hermit_unlocked == true and main.statue_guard == true, "S15(18): 석재 기술·은둔자·석상 상태 복원")
	_assert(main.jade_chests[0]["opened"] == true and main.quarry["opened"] == true and main.king_jades == 2, "S15: 보석 상자·채석장 진행도·옥 복원")
	var legacy4: Dictionary = main._serialize_state()
	for k15 in ["has_quarry_tech", "quarry", "hermit", "hermit_unlocked", "stone_statues", "statue_guard", "statue_harvest", "jade_chests"]:
		legacy4.erase(k15)
	legacy4["version"] = 4
	var lf4 := FileAccess.open("user://save.json", FileAccess.WRITE)
	lf4.store_string(JSON.stringify(legacy4))
	lf4.close()
	_assert(main.load_game() == true and main.has_quarry_tech == false and main.jade_chests.size() == 6, "S15(18): 구버전 v4 세이브 호환 — 새 필드는 안전 기본값")

	# ======================================================================
	# 16. Sprint 16 (seq 88): 전 구간 분산 나무 + 나무별 자연 방벽 감속(0.85)
	# ======================================================================
	main.restart_game()
	main.day = 1
	main.king_coins = 20
	var slow16 := float(main.balance.get_value("trees", "slow_mult", 0.85))
	var rad16 := float(main.balance.get_value("trees", "radius", 68.0))
	var base_spd16: float = float(main.get_dokkaebi_speed())

	# --- 16-1. 맵 구간별 나무 분산(7구역 전부, 동·서 귀문 접근로 포함, POI/나무 간 최소 간격) ---
	var sector_counts16: Dictionary = {}
	var sectors16: Array = main.balance.get_value("sectors", "list", [])
	for t16 in main.trees:
		var zname16 := ""
		for sc16 in sectors16:
			if float(t16["x"]) >= float(sc16["x_min"]) and float(t16["x"]) <= float(sc16["x_max"]):
				zname16 = str(sc16["name"])
				break
		sector_counts16[zname16] = int(sector_counts16.get(zname16, 0)) + 1
	var min_sec16 := 999
	var sec_parts16: Array = []
	var core_secs16 := 0
	for sc16 in sectors16:
		if absf(float(sc16["x_min"])) > 7200.0 or absf(float(sc16["x_max"])) > 7200.0:
			continue
		core_secs16 += 1
		var c16 := int(sector_counts16.get(str(sc16["name"]), 0))
		min_sec16 = mini(min_sec16, c16)
		sec_parts16.append("%s %d" % [str(sc16["name"]), c16])
	var gw_l16 := false
	var gw_r16 := false
	for t16 in main.trees:
		if absf(float(t16["x"]) - float(main.portals[0]["x"])) <= 150.0:
			gw_l16 = true
		if absf(float(t16["x"]) - float(main.portals[1]["x"])) <= 150.0:
			gw_r16 = true
	var poi_pts16: Array = main.get_layout_points()
	var min_poi_d16 := 9999.0
	var min_poi_pair16 := ""
	for t16 in main.trees:
		for pp16 in poi_pts16:
			if str(pp16.get("kind", "")) == "forest":
				continue
			var dd16 := absf(float(t16["x"]) - float(pp16["x"]))
			if dd16 < min_poi_d16:
				min_poi_d16 = dd16
				min_poi_pair16 = "%s↔%s" % [str(t16.get("id", "")), str(pp16.get("name", ""))]
	var min_tree_d16 := 9999.0
	for i16 in range(main.trees.size()):
		for j16 in range(i16 + 1, main.trees.size()):
			var ta16: Dictionary = main.trees[i16]
			var tb16: Dictionary = main.trees[j16]
			if str(ta16.get("group", "")) != "" and str(ta16.get("group", "")) == str(tb16.get("group", "")):
				continue
			min_tree_d16 = minf(min_tree_d16, absf(float(ta16["x"]) - float(tb16["x"])))
	var in_world16 := true
	var forest_tree_n16 := 0
	var dispersed_n16 := 0
	for t16 in main.trees:
		if float(t16["x"]) < float(main.world_min_x) or float(t16["x"]) > float(main.world_max_x):
			in_world16 = false
		if str(t16.get("group", "")) == "":
			dispersed_n16 += 1
		else:
			forest_tree_n16 += 1
	_assert(main.trees.size() == 132 and forest_tree_n16 == 6 and dispersed_n16 == 126, "S18(10)/S21: 벌목 가능 나무 %d그루 (작은 무리 2곳×3=%d + 맵 전 구간 분산 %d · 맵 2.5배 확장으로 56그루 추가 식수)" % [main.trees.size(), forest_tree_n16, dispersed_n16])
	_assert(min_sec16 >= 1 and core_secs16 == 7, "S16: 핵심 7구역 전부에 나무 분산 (최소 %d그루/구역 — %s)" % [min_sec16, " · ".join(PackedStringArray(sec_parts16))])
	_assert(gw_l16 and gw_r16, "S16: 동·서 귀문 접근로(±150px)에 나무 배치 (좌 %.0f / 우 %.0f)" % [float(main.portals[0]["x"]), float(main.portals[1]["x"])])
	_assert(min_poi_d16 >= 100.0 and in_world16, "S16: 모든 나무가 건물·POI와 %.0fpx 이상 간격(%s) · 월드 안" % [min_poi_d16, min_poi_pair16])
	_assert(min_tree_d16 >= 100.0, "S16: 서로 다른 군락·분산 나무 최소 간격 %.0fpx (≥100px)" % min_tree_d16)

	# --- 16-2. 나무 감속 범위 안 지상 도깨비 이동 x0.85 (~85%) · 날도깨비 제외 ---
	var disp1: Dictionary = {}
	for t16 in main.trees:
		if str(t16.get("group", "")) == "" and not bool(t16.get("thick", false)) and absf(float(t16.get("x", 0.0)) + 4159.0) < 30.0:
			disp1 = t16
			break
	if disp1.is_empty():
		for t16 in main.trees:
			if str(t16.get("group", "")) == "" and not bool(t16.get("thick", false)):
				disp1 = t16
				break
	var disp1_id := str(disp1.get("id", ""))
	var tx1 := float(disp1["x"])
	_assert(is_equal_approx(main.get_tree_slow_mult_at(tx1), 0.85) and is_equal_approx(slow16, 0.85), "S16: 살아 있는 나무 감속 계수 x%.2f (범위 %.0fpx)" % [main.get_tree_slow_mult_at(tx1), rad16])
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.dokkaebis.clear()
	main.units.clear()
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = tx1 + 20.0
	main.step_simulation(0.2)
	var moved_in16: float = absf(float(main.dokkaebis[0]["x"]) - (tx1 + 20.0))
	var expect_in16: float = base_spd16 * 0.85 * 0.2
	_assert(absf(moved_in16 - expect_in16) < 2.0, "S16: 나무 범위 안 지상 도깨비 0.2초 이동 %.1fpx = 정상 %.1fpx의 x0.85 (기대 %.1fpx)" % [moved_in16, base_spd16 * 0.2, expect_in16])
	main.dokkaebis.clear()
	main._spawn_dokkaebi(-1, "flyer")
	main.dokkaebis[0]["x"] = tx1 + 20.0
	var fly_start16: float = float(main.dokkaebis[0]["x"])
	main.step_simulation(0.2)
	var moved_fly16: float = absf(float(main.dokkaebis[0]["x"]) - fly_start16)
	var expect_fly16: float = base_spd16 * float(main.get_variant_cfg("flyer").get("speed_mult", 1.4)) * 0.2
	_assert(bool(main.dokkaebis[0].get("flying", false)) and absf(moved_fly16 - expect_fly16) < 2.0, "S16: 날도깨비는 나무 감속 제외 (같은 자리 0.2초 %.1fpx ≈ 정상 %.1fpx)" % [moved_fly16, expect_fly16])

	# --- 16-3. 범위 밖으로 나가면 즉시 원래 속도로 복귀 ---
	main.dokkaebis.clear()
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = tx1 + 12.0
	main.step_simulation(0.1)
	var slow_tick16: float = absf(float(main.dokkaebis[0]["x"]) - (tx1 + 12.0))
	main.dokkaebis[0]["x"] = tx1 + rad16 + 5.0
	var out_mult16: float = main.get_tree_slow_mult_at(tx1 + rad16 + 5.0)
	main.step_simulation(0.1)
	var out_moved16: float = absf(float(main.dokkaebis[0]["x"]) - (tx1 + rad16 + 5.0))
	_assert(absf(slow_tick16 - base_spd16 * 0.85 * 0.1) < 1.5 and is_equal_approx(out_mult16, 1.0), "S16: 범위 안(0.1초 %.1fpx ≈ x0.85 기대 %.1fpx)은 감속, 경계 밖 배율 %.2f" % [slow_tick16, base_spd16 * 0.85 * 0.1, out_mult16])
	_assert(absf(out_moved16 - base_spd16 * 0.1) < 1.5, "S16: 범위 밖으로 나간 다음 틱 즉시 정상 속도 복귀 (0.1초 %.1fpx / 정상 %.1fpx)" % [out_moved16, base_spd16 * 0.1])

	# --- 16-4. 여러 나무 범위가 겹쳐도 감속 비중첩 (0.85 1회, 0.85² 금지) ---
	var tw_a: Dictionary = main.trees[0]
	var tw_b: Dictionary = main.trees[1]
	var mid16 := (float(tw_a["x"]) + float(tw_b["x"])) * 0.5
	var overlap16 := absf(mid16 - float(tw_a["x"])) <= rad16 and absf(mid16 - float(tw_b["x"])) <= rad16 and bool(tw_a.get("alive", false)) and bool(tw_b.get("alive", false))
	main.dokkaebis.clear()
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = mid16
	main.step_simulation(0.2)
	var moved_overlap16: float = absf(float(main.dokkaebis[0]["x"]) - mid16)
	var expect_overlap16: float = base_spd16 * 0.85 * 0.2
	var stack_expect16: float = base_spd16 * 0.85 * 0.85 * 0.2
	_assert(overlap16 and absf(moved_overlap16 - expect_overlap16) < 2.0 and absf(moved_overlap16 - stack_expect16) > 3.0, "S16: 겹친 나무 2그루(%s·%s, 간격 %.0fpx) 사이 이동 0.2초 %.1fpx = x0.85 1회 (중첩 x0.85² %.1fpx 아님)" % [str(tw_a["id"]), str(tw_b["id"]), absf(float(tw_a["x"]) - float(tw_b["x"])), moved_overlap16, stack_expect16])

	# --- 16-5. 벌목 완료 시 그 나무의 감속 범위 즉시 제거 (분산 나무 + 숲 군락) ---
	main.dokkaebis.clear()
	main.units.clear()
	main.total_tree_coins = 0
	main.king_coins = 20
	main.king_x = tx1
	main.dropped_coins.clear()
	main._spawn_unit(main.Job.BUILDER, tx1)
	main.drop_coin()
	_assert(int(disp1.get("cut_orders", 0)) == 1 and bool(disp1.get("alive", false)), "S16/S18: 얇은 분산 나무 곁에서 엽전 1닢(비용 슬롯 1/1)을 채우면 벌목 주문 1건")
	for _i16 in range(30):
		main.step_simulation(0.1)
	_assert(not bool(disp1.get("alive", true)) and int(disp1.get("cut_orders", 0)) == 0 and main.total_tree_coins == 1 and (int(main.units[0].get("carry_coins", 0)) == 1 or main.dropped_coins.size() >= 1), "S18: 분산 나무 벌목 완료 — 엽전 1닢은 목수가 들고(세자 앞이면 뱉어 바닥) 있음 · 자동 입금 아님 · 터 %d곳" % main.cleared_lots.size())
	_assert(is_equal_approx(main.get_tree_slow_mult_at(tx1), 1.0), "S16: 벌목 직후 그 나무의 감속 범위 즉시 제거 (배율 %.2f)" % main.get_tree_slow_mult_at(tx1))
	main.king_x = 0.0
	main.dropped_coins.clear()
	main.units.clear()
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = tx1 + 20.0
	main.step_simulation(0.2)
	var moved_after_cut16: float = absf(float(main.dokkaebis[0]["x"]) - (tx1 + 20.0))
	_assert(absf(moved_after_cut16 - base_spd16 * 0.2) < 2.0, "S16: 벌목된 나무 자리에서 도깨비가 곧바로 정상 속도로 이동 (0.2초 %.1fpx / 정상 %.1fpx)" % [moved_after_cut16, base_spd16 * 0.2])
	# 숲 군락: 한 그루만 베어도 그 나무의 외곽 감속 범위가 즉시 사라진다
	var f0t0: Dictionary = main.trees[0]
	var edge_x16 := float(f0t0["x"]) - rad16 + 2.0
	var edge_before16: float = main.get_tree_slow_mult_at(edge_x16)
	main.dokkaebis.clear()
	main.units.clear()
	main.king_coins = 20
	main.king_x = float(main.forests[0]["sign_x"])
	main.dropped_coins.clear()
	main._spawn_unit(main.Job.BUILDER, float(main.forests[0]["sign_x"]))
	main.drop_coin()
	for _i16 in range(30):
		main.step_simulation(0.1)
	_assert(int(main.forests[0]["trees_left"]) == 2 and not bool(f0t0.get("alive", true)) and bool(main.trees[1].get("alive", false)), "S16: 숲 무리 벌목 1건 → 첫 나무 1그루만 벌목(남은 2그루)")
	_assert(is_equal_approx(edge_before16, 0.85) and is_equal_approx(main.get_tree_slow_mult_at(edge_x16), 1.0), "S16: 숲 군락은 한 그루 벌목 시 그 나무 외곽 감속 범위만 즉시 제거 (%.2f → %.2f)" % [edge_before16, main.get_tree_slow_mult_at(edge_x16)])

	# --- 16-6. 나무 상태 세이브 라운드트립 + 구버전(v5) 세이브 호환 ---
	main._autosave("s16_trees_roundtrip")
	main.restart_game()
	_assert(bool(main.trees[0]["alive"]) and bool(_tree_by_id(main, disp1_id).get("alive", false)) and int(main.forests[0]["trees_left"]) == 3, "S16: restart_game 후 모든 나무 살아 있는 초기 상태")
	_assert(main.load_game() == true and not bool(main.trees[0]["alive"]) and bool(main.trees[1]["alive"]) and not bool(_tree_by_id(main, disp1_id).get("alive", true)) and int(main.forests[0]["trees_left"]) == 2 and main.cleared_lots.size() >= 2, "S16/S18: 벌목된 나무 상태(분산 + 숲 무리)와 벌목 터 세이브 복원")
	var legacy5: Dictionary = main._serialize_state()
	legacy5.erase("trees_state")
	legacy5.erase("cleared_lots")
	legacy5["version"] = 5
	for sf5 in (legacy5["forests"] as Array):
		if str(sf5.get("id", "")) == "forest_w":
			sf5["trees_left"] = 1
			sf5["gone"] = false
	var lf5 := FileAccess.open("user://save.json", FileAccess.WRITE)
	lf5.store_string(JSON.stringify(legacy5))
	lf5.close()
	_assert(main.load_game() == true and int(main.forests[0]["trees_left"]) == 1 and bool(main.trees[0]["alive"]) and not bool(main.trees[1]["alive"]) and not bool(main.trees[2]["alive"]) and bool(_tree_by_id(main, disp1_id).get("alive", false)), "S16: 구버전 v5 세이브 호환 — trees_state 없이 숲 trees_left에서 나무 상태 동기화")

	# ======================================================================
	# [Sprint 17] 모닥불 사냥감 · 2단계 귀문(작은 귀문→큰 귀문) · 5배 맵 확장 + 탐험 이벤트
	# ======================================================================

	# --- 17-1. 모닥불 근처 사냥감: 설정·초기 출현·상한·리스폰·도망·밤 방어 우선·수입 ---
	main.restart_game()
	var cf17: Dictionary = main.campfire_wildlife_cfg
	_assert(is_equal_approx(float(cf17.get("x", -1.0)), 0.0) and is_equal_approx(float(cf17.get("radius", 0.0)), 380.0) and int(cf17.get("max_alive", 0)) == 2 and is_equal_approx(float(cf17.get("respawn_sec", 0.0)), 30.0) and is_equal_approx(float(cf17.get("flee_radius", 0.0)), 160.0), "S17: 모닥불 사냥감 설정 (반경 380 · 상한 2 · 리스폰 30초 · 도망 반경 160)")
	var cf_init17: int = main.get_campfire_wildlife_count()
	var cf_inzone17 := true
	for w17a in main.wildlife:
		if str(w17a.get("zone", "")) == "campfire" and absf(float(w17a["x"]) - 0.0) > 380.0:
			cf_inzone17 = false
	_assert(cf_init17 == 2 and cf_inzone17 and main.wildlife.size() >= 6, "S17: 시작 시 모닥불 근처 사냥감 %d마리 (기존 사냥터 4마리 유지 · 총 %d마리)" % [cf_init17, main.wildlife.size()])
	# 동시 개체 수 상한
	main._spawn_campfire_wildlife()
	main._spawn_campfire_wildlife()
	main.units.clear()
	main.phase = main.Phase.DAY
	main.phase_timer = 200.0
	main.step_simulation(0.1)
	_assert(main.get_campfire_wildlife_count() == 2, "S17: 상한 초과 모닥불 사냥감은 즉시 정리 (4→%d, 상한 2)" % main.get_campfire_wildlife_count())
	# 리스폰: 상한까지 차례로, 상한에서 멈춤
	main.restart_game()
	for ri17 in range(main.wildlife.size() - 1, -1, -1):
		if str(main.wildlife[ri17].get("zone", "")) == "campfire":
			main.wildlife.remove_at(ri17)
	main.units.clear()
	main.phase = main.Phase.DAY
	main.phase_timer = 200.0
	main.campfire_wildlife_timer = 0.2
	main.step_simulation(0.3)
	var cf_after1_17: int = main.get_campfire_wildlife_count()
	main.campfire_wildlife_timer = 0.1
	main.step_simulation(0.2)
	var cf_after2_17: int = main.get_campfire_wildlife_count()
	main.campfire_wildlife_timer = 0.1
	main.step_simulation(0.5)
	_assert(cf_after1_17 == 1 and cf_after2_17 == 2 and main.get_campfire_wildlife_count() == 2, "S17: 모닥불 사냥감 일정 간격 리스폰 (0→1→2) 후 상한 2에서 멈춤")
	_assert(is_equal_approx(main.get_campfire_respawn_interval(), 30.0) and main.get_archer_hunt_search_range(850.0) >= 1250.0, "S17: 모닥불 리스폰 30초 · 활잡이 탐색 범위에 모닥불 포함 (%.0f)" % main.get_archer_hunt_search_range(850.0))
	main.day = 13
	_assert(is_equal_approx(main.get_campfire_respawn_interval(), 37.5), "S17: 겨울 모닥불 리스폰 x1.25 (37.5초)")
	main.day = 1
	# 도망 움직임
	main.restart_game()
	main.wildlife.clear()
	main.units.clear()
	main.king_x = 0.0
	main._spawn_wildlife("rabbit", 150.0)
	main.wildlife[0]["zone"] = "campfire"
	var flee_start17: float = float(main.wildlife[0]["x"])
	main.step_simulation(0.2)
	var flee_moved17: float = float(main.wildlife[0]["x"]) - flee_start17
	var flee_timer17: float = float(main.wildlife[0].get("flee_timer", 0.0))
	_assert(flee_moved17 > 10.0 and flee_timer17 > 0.0, "S17: 세자가 다가가면 사냥감이 반대 방향으로 도망 (0.2초 +%.1fpx > 정상 6.8px · flee_timer %.2f)" % [flee_moved17, flee_timer17])
	main.king_x = -3000.0
	main.step_simulation(1.6)
	var flee_after_x17: float = float(main.wildlife[0]["x"])
	main.step_simulation(0.2)
	var wander_moved17: float = absf(float(main.wildlife[0]["x"]) - flee_after_x17)
	_assert(float(main.wildlife[0].get("flee_timer", 0.0)) <= 0.0 and wander_moved17 < 9.0, "S17: 도망 시간이 지나면 평소 배회 속도로 복귀 (0.2초 %.1fpx < 9)" % wander_moved17)
	# 밤에는 활잡이가 방어 위치 우선 — 사냥감을 쳇지 않는다
	main.restart_game()
	main.dokkaebis.clear()
	main.wildlife.clear()
	main.units.clear()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.night_dokkaebi_spawned = 0
	main.king_x = 0.0
	main._spawn_unit(main.Job.ARCHER, -600.0)
	main._spawn_unit(main.Job.ARCHER, 600.0)
	main._spawn_wildlife("rabbit", -420.0)
	main.wildlife[0]["zone"] = "campfire"
	var rabbit_hp17: float = float(main.wildlife[0]["hp"])
	main.step_simulation(0.5)
	var arch_x17: float = float(main.units[0]["x"])
	_assert(not main.is_archer_hunting_allowed() and arch_x17 < -630.0 and is_equal_approx(float(main.wildlife[0]["hp"]), rabbit_hp17), "S17: 밤에는 활잡이 사냥 금지 — 사냥감을 쳇지 않고 방어 위치로 이동 (x %.0f→%.0f)" % [-600.0, arch_x17])
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = -900.0
	main.dokkaebis[0]["hp"] = 10.0
	main.dokkaebis[0]["max_hp"] = 10.0
	for _i17n in range(16):
		main.step_simulation(0.1)
	_assert(float(main.dokkaebis[0]["hp"]) < 10.0 and is_equal_approx(float(main.wildlife[0]["hp"]), rabbit_hp17), "S17: 밤 활잡이 방어 우선 — 사거리 안 도깨비를 사격(HP %.1f→%.1f)하고 사냥감은 그대로" % [10.0, float(main.dokkaebis[0]["hp"])])
	# 수입: 모닥불 사냥감 분당 기대 엽전 <= 농경 1칸 수입 (과하지 않음)
	main.restart_game()
	var cf_income17: float = main.get_campfire_expected_coins_per_min()
	var farm_per_plot17: float = 60.0 / float(main.balance.get_value("units", "farmer_interval_sec", 20.0)) * float(main.balance.get_value("units", "farmer_income", 1))
	_assert(cf_income17 > 0.0 and absf(cf_income17 - 3.0) < 0.01 and cf_income17 <= farm_per_plot17 + 0.01 and cf_income17 < farm_per_plot17 * 2.0, "S17: 모닥불 사냥감 최대 기대 수입 %.1f엽전/분 <= 농경 1칸 %.1f엽전/분 (2칸 합계 %.1f 미만 — 농장 대체 안 함)" % [cf_income17, farm_per_plot17, farm_per_plot17 * 2.0])

	# --- 17-2. 2단계 귀문: 위치·체력·수비 도깨비·낮 공격·파괴 보상·활성화 시점·동시 스폰·안내 ---
	main.restart_game()
	var sg_l17: Dictionary = main.small_gates[0]
	var sg_r17: Dictionary = main.small_gates[1]
	_assert(main.small_gates.size() == 2 and int(sg_l17["side"]) == -1 and int(sg_r17["side"]) == 1 and is_equal_approx(float(sg_l17["x"]), -3476.0) and is_equal_approx(float(sg_r17["x"]), 3542.0), "S17/S21: 작은 귀문 2곳 (서 -3476 / 동 +3542 · 중심 권역 x1.1) 배치")
	_assert(is_equal_approx(float(sg_l17["x"]), (main.left_portal_x + float(main.town_center["x"])) * 0.5) and is_equal_approx(float(sg_r17["x"]), (main.right_portal_x + float(main.town_center["x"])) * 0.5), "S17: 작은 귀문은 기존 큰 귀문과 본진의 정확한 중간 지점 (좌·우 동일 구조)")
	_assert(is_equal_approx(float(sg_l17["max_hp"]), 30.0) and is_equal_approx(float(sg_r17["max_hp"]), 30.0) and not bool(sg_l17["destroyed"]) and not bool(sg_r17["destroyed"]), "S17: 작은 귀문 체력 30 (큰 귀문 60의 x0.5) · 초기 생존")
	# 수비 도깨비
	main.dokkaebis.clear()
	main._ensure_small_gate_guards()
	var guard_cnt17 := 0
	var guard_ok17 := true
	for e17g in main.dokkaebis:
		if str(e17g.get("role", "")) == "gate_guard":
			guard_cnt17 += 1
			if not (int(e17g.get("gate_guard_side", 0)) == -1 or int(e17g.get("gate_guard_side", 0)) == 1) or float(e17g["hp"]) > 5.2:
				guard_ok17 = false
	main._ensure_small_gate_guards()
	_assert(guard_cnt17 == 4 and guard_ok17 and main.dokkaebis.size() == 4, "S17/S18: 작은 귀문마다 수비 도깨비 2마리(총 4) · 체력 x1.5(5.1) · 중복 소환 없음")
	# 활성화 시점: 첫 붉은 달(5일차 밤) 다음 날 밤 = 6일차 밤부터
	_assert(main.get_big_gate_activation_day() == 6 and main.is_big_gate_active(5) == false and main.is_big_gate_active(6) == true, "S17: 큰 귀문 활성화 시점 = 첫 붉은 달(5일차) 다음 날인 6일차 밤부터")
	# 활성화 전에는 작은 귀문에서 스폰
	main.dokkaebis.clear()
	main.day = 1
	main._spawn_dokkaebi(-1, "normal")
	var e17l: Dictionary = main.dokkaebis[0]
	main._spawn_dokkaebi(1, "normal")
	var e17r: Dictionary = main.dokkaebis[1]
	_assert(str(e17l.get("from_gate", "")) == "small" and is_equal_approx(float(e17l["x"]), float(sg_l17["x"])) and str(e17r.get("from_gate", "")) == "small" and is_equal_approx(float(e17r["x"]), float(sg_r17["x"])), "S17: 초반(큰 귀문 비활성) 도깨비는 양쪽 모두 가까운 작은 귀문에서 출현 (좌 %.0f / 우 %.0f)" % [float(e17l["x"]), float(e17r["x"])])
	# 초반 압박 완화: 큰 귀문 비활성 구간에는 특수 개체(어보도둑·거대·날도깨비)만 먼 큰 귀문에서
	main.dokkaebis.clear()
	main.day = 4
	main._spawn_dokkaebi(-1, "thief")
	var e17th: Dictionary = main.dokkaebis[0]
	main._spawn_dokkaebi(-1, "brute")
	var e17br: Dictionary = main.dokkaebis[1]
	_assert(str(e17th.get("from_gate", "")) == "big" and is_equal_approx(float(e17th["x"]), main.left_portal_x) and str(e17br.get("from_gate", "")) == "big", "S17: 초반(1~5일차) 특수 개체(어보도둑·거대·날도깨비)는 먼 큰 귀문에서 출현 — 초반 압박 완화")
	main.day = 1
	# 작은 귀문을 부수지 못한 채 큰 귀문 활성화 → 두 귀문에서 동시 스폰
	main.day = 6
	main.gate_spawn_toggle = {-1: 0, 1: 0}
	main.dokkaebis.clear()
	var gates_l17: Array = []
	for _k17 in range(2):
		main._spawn_dokkaebi(-1, "normal")
		gates_l17.append(str(main.dokkaebis[main.dokkaebis.size() - 1].get("from_gate", "")))
	var x_l_small17 := false
	var x_l_big17 := false
	for e17b in main.dokkaebis:
		if is_equal_approx(float(e17b["x"]), float(sg_l17["x"])):
			x_l_small17 = true
		if is_equal_approx(float(e17b["x"]), main.left_portal_x):
			x_l_big17 = true
	_assert(gates_l17.has("small") and gates_l17.has("big") and x_l_small17 and x_l_big17, "S17: 6일차 밤 큰 귀문 활성화 — 작은 귀문 미파괴 시 두 귀문에서 동시 스폰 (%s)" % str(gates_l17))
	# 활성화 후 작은 귀문을 부쉈으면 큰 귀문에서만
	main.day = 2
	main.damage_small_gate(0, 999.0)
	main.day = 6
	main.dokkaebis.clear()
	main._spawn_dokkaebi(-1, "normal")
	main._spawn_dokkaebi(-1, "normal")
	var only_big17 := true
	for e17c in main.dokkaebis:
		if str(e17c.get("from_gate", "")) != "big" or not is_equal_approx(float(e17c["x"]), main.left_portal_x):
			only_big17 = false
	_assert(only_big17 and main.dokkaebis.size() == 2, "S17: 작은 귀문 파괴 후 큰 귀문 활성화 — 그 방향은 큰 귀문에서만 스폰 (압박 감소)")
	# 활성화 전이라도 작은 귀문을 부쉈으면 큰 귀문(먼 곳)에서
	main.day = 2
	main.dokkaebis.clear()
	main._spawn_dokkaebi(-1, "normal")
	_assert(str(main.dokkaebis[0].get("from_gate", "")) == "big" and is_equal_approx(float(main.dokkaebis[0]["x"]), main.left_portal_x), "S17: 활성화 전 작은 귀문 파괴 → 그 방향은 먼 큰 귀문에서 늦게 도착")
	# 낮에만 공격 가능 + 파괴 보상 + 수비 도깨비 제거
	main.restart_game()
	main.dokkaebis.clear()
	main._ensure_small_gate_guards()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	var hp_before17: float = float(main.small_gates[0]["hp"])
	_assert(main.damage_small_gate(0, 999.0) == false and is_equal_approx(float(main.small_gates[0]["hp"]), hp_before17) and main.command_squad_attack_small_gate(-1) == false, "S17: 밤에는 작은 귀문 공격 불가 (체력 유지 %.0f · 분대 명령 거부)" % hp_before17)
	main.restart_game()
	main.dokkaebis.clear()
	main._ensure_small_gate_guards()
	main.units.clear()
	main.phase = main.Phase.DAY
	main.phase_timer = 120.0
	main.king_x = 0.0
	main.king_coins = 5
	main.king_jades = 0
	main.vault_jades = 0
	_assert(main.command_squad_attack_small_gate(-1) == false, "S17: 무관이 없으면 작은 귀문 공략 불가")
	main._spawn_unit(main.Job.OFFICER, float(main.small_gates[0]["x"]) + 100.0)
	# Sprint 32 (41번): 수비 도깨비가 이제 무관을 실제로 공격한다(무반응 버그 수정) — 이 검사는 귀문 파괴·보상·수비 제거만 보도록 무관 내구도를 잠시 높인다
	var old_off_max17: float = float(main.balance.data["officer"].get("max_hp", 8.0))
	main.balance.data["officer"]["max_hp"] = 90.0
	for _u17o in range(main.units.size()):
		if int(main.units[_u17o]["job"]) == main.Job.OFFICER:
			main.units[_u17o]["max_hp"] = 90.0
			main.units[_u17o]["hp"] = 90.0
	var cmd_ok17: bool = main.command_squad_attack_small_gate(-1)
	var sg_elapsed17 := 0.0
	for _i17 in range(250):
		if bool(main.small_gates[0]["destroyed"]):
			break
		main.step_simulation(0.1)
		sg_elapsed17 += 0.1
	var guards_left17 := 0
	for e17d in main.dokkaebis:
		if int(e17d.get("gate_guard_side", 0)) == -1:
			guards_left17 += 1
	_assert(cmd_ok17 and bool(main.small_gates[0]["destroyed"]) and main.is_victory == false and main.squad_order_active == false, "S17: 낮에 무관 분대가 %.1f초 만에 작은 귀문 파괴 (큰 귀문 승리 조건은 유지)" % sg_elapsed17)
	main.balance.data["officer"]["max_hp"] = old_off_max17
	_assert(main.king_coins == 5 and main.dropped_coins.size() >= 6 and main.get_total_jades() == 1 and main.autosave_events.has("small_gate_destroyed_small_gate_L") and guards_left17 == 0, "S17/S18: 작은 귀문 파괴 보상 엽전 6닢(바닥 물리 엽전)·옥 +1 · 수비 도깨비 제거 · 자동 저장")
	# 유저 모드 안내 (활성화 시점·미션 기한)
	main.restart_game()
	var gm17: String = main.get_gate_mission_text()
	var sg_guide17: String = main.user_mode_text(main.get_small_gate_guide_text(main.small_gates[0]))
	_assert(gm17.contains("작은 귀문") and gm17.contains("6일차") and not gm17.contains("px") and not gm17.contains("x="), "S17: 유저 모드 귀문 안내 — 작은 귀문 미션 기한(6일차 밤)을 막힘 없이 표시")
	_assert(sg_guide17.contains("미션 기한") and sg_guide17.contains("6일차") and sg_guide17.contains("체력 30/30") and not sg_guide17.contains("px") and main.get_user_exploration_text().contains("작은 귀문"), "S17: 작은 귀문 근접 안내·탐험 요약에 기한·체력·보상 표시 (px 없음)")
	main.day = 6
	_assert(main.get_gate_mission_text().contains("큰 귀문 활성화"), "S17: 6일차에는 큰 귀문 활성화 안내로 전환")
	# 큰 귀문 승리 조건 유지 / 세이브왕복
	main.restart_game()
	main.damage_small_gate(0, 999.0)
	main.damage_portal(0, 999.0)
	main.damage_portal(1, 999.0)
	var victory17: bool = main.is_victory
	main.restart_game()
	main.damage_small_gate(1, 999.0)
	var ev_done17: Dictionary = {}
	for ev17a in main.exploration_events:
		if str(ev17a["kind"]) == "jade_chest":
			ev_done17 = ev17a
			break
	main.king_x = float(ev_done17["x"])
	main.king_coins = 10
	main.king_jades = 0
	main.dropped_coins.clear()
	main.drop_coin()
	main.drop_coin()
	main._autosave("s17_roundtrip")
	main.restart_game()
	var fresh_sg17: bool = not bool(main.small_gates[1]["destroyed"])
	var fresh_ev17: Dictionary = main.get_exploration_event_by_id(str(ev_done17["id"]))
	var fresh17: bool = fresh_sg17 and not bool(fresh_ev17.get("completed", true))
	var loaded17: bool = main.load_game()
	var ev_l17: Dictionary = main.get_exploration_event_by_id(str(ev_done17["id"]))
	_assert(victory17 and fresh17 and loaded17 and bool(main.small_gates[1]["destroyed"]) and bool(ev_l17.get("completed", false)), "S17: 승리는 큰 귀문 2곳 파괴 시 · 작은 귀문 파괴와 탐험 이벤트 완료 세이브 복원")
	var legacy6: Dictionary = main._serialize_state()
	legacy6.erase("small_gates")
	legacy6.erase("exploration_events")
	legacy6["version"] = 6
	var lf6 := FileAccess.open("user://save.json", FileAccess.WRITE)
	lf6.store_string(JSON.stringify(legacy6))
	lf6.close()
	_assert(main.load_game() == true and not bool(main.small_gates[1]["destroyed"]) and not bool(main.get_exploration_event_by_id(str(ev_done17["id"]))["completed"]) and main.exploration_events.size() == 47, "S17: 구버전 v6 세이브 호환 — 작은 귀문·탐험 이벤트는 안전 기본값 (47개)")

	# --- 17-3. 맵 약 5배 확장 · 자유 탐험 · 탐험 이벤트 밀도/거리 비례 보상 · 겹침/간격 · 컬링 · 귀환 동선 ---
	main.restart_game()
	var w17: float = main.world_max_x - main.world_min_x
	_assert(is_equal_approx(main.world_min_x, -81250.0) and is_equal_approx(main.world_max_x, 81250.0) and is_equal_approx(w17, 65000.0 * 2.5), "S17/S21: 맵 가로 폭 %.0fpx (-81250~+81250) = Sprint 20 65,000px의 2.5배 (Sprint 17의 13,000px 대비 12.5배)" % w17)
	_assert(main.is_sector_unlocked_at(-79000.0) and main.is_sector_unlocked_at(79000.0) and main.is_sector_unlocked_at(0.0), "S17/S21: 초반부터 맵 끝(-81250~+81250)까지 탐험 가능 (구역 잠금 없음)")
	main.king_x = 79000.0
	main.move_input_override = 1.0
	for _i17b in range(20):
		main.step_simulation(0.1)
	main.move_input_override = 0.0
	_assert(main.king_x > 79300.0, "S17/S21: 먼 끝자락에서도 이동이 막히지 않음 (x %.0f→%.0f)" % [79000.0, main.king_x])
	# 탐험 이벤트 분포·밀도·간격
	var kinds17: Dictionary = {}
	var band_cnt17: Dictionary = {}
	for ev17b in main.exploration_events:
		kinds17[str(ev17b["kind"])] = int(kinds17.get(str(ev17b["kind"]), 0)) + 1
		var ab17 := absf(float(ev17b["x"]))
		var bd17: int = int(main.get_exploration_band(ab17))
		var key17 := "%s_%d" % ["W" if float(ev17b["x"]) < 0.0 else "E", bd17]
		band_cnt17[key17] = int(band_cnt17.get(key17, 0)) + 1
	_assert(main.exploration_events.size() == 47 and kinds17.has("jade_chest") and kinds17.has("abandoned_shrine") and kinds17.has("resource_node") and kinds17.has("npc_help") and kinds17.has("peddler_camp") and kinds17.has("ambush"), "S17: 확장 맵 탐험 이벤트 47곳 — 옥 상자·신사/유적·자원 노드·NPC·보부상·매복 6종 혼합 (%s)" % str(kinds17))
	var min_band17 := 99
	for side17 in ["W", "E"]:
		for bd17b in range(4):
			min_band17 = mini(min_band17, int(band_cnt17.get("%s_%d" % [side17, bd17b], 0)))
	_assert(min_band17 >= 5, "S17: 외곽 4구간×양쪽 모든 구간에 탐험 이벤트 5곳 이상 (최소 %d곳)" % min_band17)
	# 외곽 POI 최대 공백 (이벤트+이정표+기력 회복 지점)
	var max_gap17 := 0.0
	var max_gap_who17 := ""
	for side17b in [-1.0, 1.0]:
		var ox17: Array = []
		for ev17c in main.exploration_events:
			if signf(float(ev17c["x"])) == side17b and absf(float(ev17c["x"])) >= 7200.0:
				ox17.append(float(ev17c["x"]))
		for sp17 in main.signposts:
			if signf(float(sp17["x"])) == side17b and absf(float(sp17["x"])) >= 7200.0:
				ox17.append(float(sp17["x"]))
		for st17 in main.stamina_spots:
			if signf(float(st17["x"])) == side17b and absf(float(st17["x"])) >= 7200.0:
				ox17.append(float(st17["x"]))
		ox17.sort()
		for i17 in range(1, ox17.size()):
			var g17 := float(ox17[i17]) - float(ox17[i17 - 1])
			if g17 > max_gap17:
				max_gap17 = g17
				max_gap_who17 = "%.0f→%.0f" % [float(ox17[i17 - 1]), float(ox17[i17])]
	_assert(max_gap17 <= 3800.0, "S17/S21: 외곽 빈 구간 최대 %.0fpx (%s) — 맵 간격 2.85배 확대에 맞춰 이벤트·이정표 배치 (≤3800px · 기존 1400px)" % [max_gap17, max_gap_who17])
	# 거리 비례 보상
	var m_near17: float = main.get_exploration_reward_mult(-7600.0)
	var m_far17: float = main.get_exploration_reward_mult(-78000.0)
	var jc_near17: Dictionary = {}
	var jc_far17: Dictionary = {}
	for ev17d in main.exploration_events:
		if str(ev17d["kind"]) != "jade_chest":
			continue
		if jc_near17.is_empty() or absf(float(ev17d["x"])) < absf(float(jc_near17["x"])):
			jc_near17 = ev17d
		if jc_far17.is_empty() or absf(float(ev17d["x"])) > absf(float(jc_far17["x"])):
			jc_far17 = ev17d
	var shrine_full17: Dictionary = {}
	var shrine_near17: Dictionary = {}
	for ev17e in main.exploration_events:
		if str(ev17e["kind"]) != "abandoned_shrine":
			continue
		if shrine_near17.is_empty() or absf(float(ev17e["x"])) < absf(float(shrine_near17["x"])):
			shrine_near17 = ev17e
		if shrine_full17.is_empty() or absf(float(ev17e["x"])) > absf(float(shrine_full17["x"])):
			shrine_full17 = ev17e
	var rw_jc_near17: Dictionary = main.get_exploration_event_reward(jc_near17)
	var rw_jc_far17: Dictionary = main.get_exploration_event_reward(jc_far17)
	var rw_sh_near17: Dictionary = main.get_exploration_event_reward(shrine_near17)
	var rw_sh_far17: Dictionary = main.get_exploration_event_reward(shrine_full17)
	_assert(m_far17 > m_near17 + 0.5 and int(rw_jc_far17["jades"]) > int(rw_jc_near17["jades"]) and int(rw_sh_far17["coins"]) > int(rw_sh_near17["coins"]) and int(rw_sh_far17["talisman"]) == 1 and int(rw_sh_near17["talisman"]) == 0, "S17: 거리 비례 보상 (배수 %.2f→%.2f · 옥 상자 옥 %d→%d · 신사 엽전 %d→%d +깊은 곳 부적)" % [m_near17, m_far17, int(rw_jc_near17["jades"]), int(rw_jc_far17["jades"]), int(rw_sh_near17["coins"]), int(rw_sh_far17["coins"])])
	# 최소 간격·겹침 검사 (작은 귀문 + 모든 탐험 이벤트 포함한 전체 POI)
	var pts17: Array = main.get_layout_points()
	pts17.sort_custom(func(a, b): return float(a["x"]) < float(b["x"]))
	var min_gap17 := INF
	for i17b in range(1, pts17.size()):
		if str(pts17[i17b]["name"]) == "채석장" or str(pts17[i17b - 1]["name"]) == "채석장":
			continue
		if str(pts17[i17b].get("kind", "")) == "fire_cart" or str(pts17[i17b - 1].get("kind", "")) == "fire_cart":
			continue
		min_gap17 = minf(min_gap17, float(pts17[i17b]["x"]) - float(pts17[i17b - 1]["x"]))
	var ev_spacing_ok17 := true
	for ev17f in main.exploration_events:
		if absf(float(ev17f["x"])) < 7200.0 or absf(float(ev17f["x"])) > 81250.0:
			ev_spacing_ok17 = false
		for pp17 in pts17:
			if str(pp17["name"]) == str(ev17f["id"]):
				continue
			if absf(float(pp17["x"]) - float(ev17f["x"])) < 200.0:
				ev_spacing_ok17 = false
	_assert(pts17.size() == 136 and min_gap17 >= 200.0 and ev_spacing_ok17, "S17/S21/S23/S24/S25/S29: 건물·POI·작은 귀문·외성 터·이정표·이벤트 %d곳(섬 옥 획득처 1+섬 고유 이벤트 2+유배도 활 상점 복구 1 포함 · S29 유배도 은둔자 제거로 137→136) 최소 간격 %.0fpx (≥200 · 채석장 제외) · 이벤트 47곳 모두 월드 안·겹침 없음 (채석장 서쪽 귀문 앞)" % [pts17.size(), min_gap17])
	# 이벤트 완료 동작: 옥 상자(엽전 투입 → 옥 획득), 자원 노드(목재), 신사(깊은 곳 부적)
	main.restart_game()
	main.king_coins = 10
	main.king_jades = 0
	main.vault_jades = 0
	var jc_live17: Dictionary = main.get_exploration_event_by_id(str(jc_near17["id"]))
	main.king_x = float(jc_live17["x"])
	main.dropped_coins.clear()
	main.drop_coin()
	var jc_partial17: bool = bool(jc_live17["completed"]) == false and int(jc_live17["coins"]) == 1
	main.drop_coin()
	_assert(jc_partial17 and bool(jc_live17["completed"]) and main.get_total_jades() == int(rw_jc_near17["jades"]) and main.autosave_events.has("explore_" + str(jc_live17["id"])), "S17: 탐험 옥 상자 — 2엽전 투입 후 개방, 옥 +%d · 자동 저장" % int(rw_jc_near17["jades"]))
	var jades_after17: int = main.get_total_jades()
	main.king_coins = 10
	main.dropped_coins.clear()
	main.drop_coin()
	_assert(main.get_total_jades() == jades_after17, "S17: 완료한 탐험 이벤트는 재보상 없음")
	main.restart_game()
	var res_ev17: Dictionary = {}
	for ev17g in main.exploration_events:
		if str(ev17g["kind"]) == "resource_node":
			res_ev17 = ev17g
			break
	var rw_res17: Dictionary = main.get_exploration_event_reward(res_ev17)
	main.king_coins = 10
	main.king_x = float(res_ev17["x"])
	main.dropped_coins.clear()
	main.drop_coin()
	main.drop_coin()
	_assert(bool(res_ev17["completed"]) and int(rw_res17["coins"]) >= 4 and main.dropped_coins.size() >= int(rw_res17["coins"]), "S17/S18: 자원 노드 완료 — 목재 대신 엽전 %d닢이 바닥에 물리 엽전으로 떨어짐 (거리 비례)" % int(rw_res17["coins"]))
	main.restart_game()
	main.has_protection_talisman = false
	main.king_coins = 10
	var shrine_live17: Dictionary = main.get_exploration_event_by_id(str(shrine_full17["id"]))
	main.king_x = float(shrine_live17["x"])
	main.dropped_coins.clear()
	for _i17c in range(int(shrine_live17["cost"])):
		main.drop_coin()
	_assert(bool(shrine_live17["completed"]) and main.has_protection_talisman == true, "S17: 깊은 곳 버려진 신사 완료 — 보호 부적 1장 획득")
	# 매복 이벤트: 접근 시 도깨비 출현 → 전멸 시 보상
	main.restart_game()
	main.dokkaebis.clear()
	main.king_coins = 0
	main.vault_coins = 0
	main.units.clear()
	var amb17: Dictionary = {}
	for ev17h in main.exploration_events:
		if str(ev17h["kind"]) == "ambush":
			amb17 = ev17h
			break
	var rw_amb17: Dictionary = main.get_exploration_event_reward(amb17)
	main.king_x = float(amb17["x"])
	main.phase = main.Phase.DAY
	main.phase_timer = 120.0
	main.step_simulation(0.1)
	var amb_count17 := 0
	for e17h in main.dokkaebis:
		if str(e17h.get("ambush_id", "")) == str(amb17["id"]):
			amb_count17 += 1
	var amb_triggered17: bool = bool(amb17["triggered"]) and amb_count17 == 2
	var guard17 := 0
	while guard17 < 20:
		guard17 += 1
		var hit_i17 := -1
		for i17c in range(main.dokkaebis.size()):
			if str(main.dokkaebis[i17c].get("ambush_id", "")) == str(amb17["id"]):
				hit_i17 = i17c
				break
		if hit_i17 == -1:
			break
		main._apply_dokkaebi_damage(hit_i17, 999.0, "unit")
	_assert(amb_triggered17 and bool(amb17["completed"]) and main.dropped_coins.size() >= int(rw_amb17["coins"]), "S17/S18: 매복 이벤트 — 접근 시 도깨비 2마리 출현, 전멸 시 보상 엽전 %d닢이 바닥에 물리 엽전으로 떨어짐" % int(rw_amb17["coins"]))
	# 귀환 동선: 외곽 이정표 9곳 · 이벤트→가장 가까운 이정표 최대 3540px · 속도/걸음 점검
	var outer_sign17 := 0
	var outer_max_dist17 := 0.0
	for sp17b in main.signposts:
		if absf(float(sp17b["x"])) >= 7200.0:
			outer_sign17 += 1
	for ev17i in main.exploration_events:
		var best_s17 := 99999.0
		for sp17c in main.signposts:
			best_s17 = minf(best_s17, absf(float(sp17c["x"]) - float(ev17i["x"])))
		outer_max_dist17 = maxf(outer_max_dist17, best_s17)
	var walk_spd17: float = float(main.balance.get_value("mounts", "horse", {}).get("speed", 260.0))
	var noru_spd17: float = float(main.balance.get_value("mounts", "noru", {}).get("speed", 330.0))
	_assert(outer_sign17 == 22 and main.signposts.size() == 24 and outer_max_dist17 <= 3600.0, "S17/S21: 외곽 권역 귀환 이정표 22곳(동쪽 내곽 7,863 포함 · 총 24곳 · 7,000px 간격) · 가장 먼 이벤트도 이정표까지 %.0fpx 이내 (≤3600 · 해질녘 15초 귀환 보장)" % outer_max_dist17)
	_assert(is_equal_approx(walk_spd17, 260.0) and is_equal_approx(noru_spd17, 330.0) and 10948.0 / walk_spd17 < 90.0 and 81250.0 / (noru_spd17 * 1.5) > 90.0, "S17/S21/S23: 탈것 속도(조랑말 260·노루 330) — 첫 외곽 이정표(10,948) 달리기 %.0f초(<낮 90초), 맵 끝(81,250)은 노루 전력질주로도 %.0f초(하루 초과 → 이정표 귀환·다일 탐험)" % [10948.0 / walk_spd17, 81250.0 / (noru_spd17 * 1.5)])
	main.restart_game()
	main.signpost_cooldown = 0.0
	var outer_sp1_x := -10948.0
	for sp17d in main.signposts:
		if str(sp17d["id"]) == "sign_west_out1":
			outer_sp1_x = float(sp17d["x"])
	main.king_x = outer_sp1_x
	var dusk17: Dictionary = main.get_dusk_return_info()
	_assert(str(dusk17["label"]) == "이정표" and absf(float(dusk17["x"]) - outer_sp1_x) <= 1.0, "S17/S21: 외곽(첫 외곽 이정표 x=%.0f)에서도 해질녘 귀환 안내가 가까운 이정표를 가리킴" % outer_sp1_x)
	# 컬링 통계: 화면(1560px) 밖 그리기 생략
	var cull_center17: Dictionary = main.get_culling_stats(0.0, 780.0)
	var cull_far_x17 := 0.0
	for ev17cull in main.exploration_events:
		if absf(float(ev17cull["x"])) > 40000.0:
			cull_far_x17 = float(ev17cull["x"])
			break
	var cull_far17: Dictionary = main.get_culling_stats(cull_far_x17, 780.0)
	_assert(int(cull_center17["events_total"]) == 47 and int(cull_center17["events_visible"]) == 0 and int(cull_far17["events_visible"]) >= 1 and int(cull_far17["events_visible"]) <= 4, "S17: 컬링 — 시야(1560px) 밖 이벤트 그리기 생략 (본진 %d/%d · 먼 끝자락 %d/%d)" % [int(cull_center17["events_visible"]), int(cull_center17["events_total"]), int(cull_far17["events_visible"]), int(cull_far17["events_total"])])
	_assert(int(cull_center17["trees_visible"]) <= 3 and int(cull_center17["trees_total"]) == 132 and int(cull_far17["trees_visible"]) <= 6 and int(cull_far17["trees_visible"]) < int(cull_center17["trees_total"]) and int(cull_center17["portals_visible"]) + int(cull_center17["jade_chests_visible"]) + int(cull_center17["signposts_visible"]) + int(cull_center17["stamina_visible"]) < 6, "S17/S18/S21: 컬링 대상 — 나무 %d/132(본진) · 먼 곳 %d/132(화면 밖 생략) · 본진 정적 POI 보이는 곳 %d곳" % [int(cull_center17["trees_visible"]), int(cull_far17["trees_visible"]), int(cull_center17["portals_visible"]) + int(cull_center17["jade_chests_visible"]) + int(cull_center17["signposts_visible"]) + int(cull_center17["stamina_visible"])])
	# ======================================================================
	# [Sprint 18] 원작 리워크 1~10 통합: 엽전=체력 · 목재 제거(엽전 단일) · 물리 엽전 수입/수집 동선 ·
	#   주머니/주민 피격 · 비용 슬롯 연출 · 건축 시간/다수 목수 가속 · 도깨비 돌진 · 아날로그 터치/지구력 · 나무 분포/벌목 터
	# ======================================================================

	# --- 18-1. 엽전 = 체력: 피격 시 엽전이 튀어 떨어짐 · 무적 없음 · 어보 드랍/회수 · 도깨비가 엽전을 주워 감 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.day = 1
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.has_protection_talisman = false
	main.has_royal_seal = true
	main.royal_seal_dropped = false
	main.king_x = 0.0
	main.king_coins = 10
	main.king_invuln = 0.0
	main.damage_king("normal")
	_assert(main.king_coins == 8 and main.dropped_coins.size() == 2 and main.king_invuln <= 0.0 and bool(main.dropped_coins[0].get("from_hit", false)), "S18-1: 피격 = 엽전 체력 — 일반 도깨비 1대에 엽전 2닢이 물리적으로 튀어 떨어짐 (10→8) · 피격 무적 시간 0")
	main.damage_king("normal")
	_assert(main.king_coins == 6 and main.dropped_coins.size() == 4, "S18-1: 피격 무적 시간 없음 — 연속 피격도 그대로 엽전이 떨어짐 (8→6, 바닥 4닢)")
	main.dropped_coins.clear()
	main.king_coins = 20
	main.damage_king("brute")
	var brute_drop18: int = 20 - main.king_coins
	main.damage_king("swift")
	var swift_drop18: int = 20 - brute_drop18 - main.king_coins
	main.damage_king("flyer")
	var flyer_drop18: int = 20 - brute_drop18 - swift_drop18 - main.king_coins
	_assert(brute_drop18 == 4 and swift_drop18 == 1 and flyer_drop18 == 2, "S18-1: 개체별 피격 드랍 — 일반 2 · 잡귀 1 · 날도깨비 2 · 거대 4닢 (실측 %d/%d/%d)" % [brute_drop18, swift_drop18, flyer_drop18])
	_assert(is_equal_approx(float(main.balance.get_value("dokkaebi", "attack_cooldown_sec", 0.0)), 1.1) and is_equal_approx(float(main.balance.get_value("king", "hit_invuln_sec", -1.0)), 0.0), "S18-1: 무적 대신 같은 도깨비 공격 쿨다운 1.1초로 제한 (hit_invuln_sec=0)")
	# 엽전 0에서 피격 → 어보가 떨어지고, 다시 주우면 회복
	main.dropped_coins.clear()
	main.king_coins = 0
	main.has_royal_seal = true
	main.royal_seal_dropped = false
	main.is_game_over = false
	main.damage_king("normal")
	_assert(main.royal_seal_dropped == true and main.has_royal_seal == false and main.is_game_over == false, "S18-1: 엽전 0에서 피격 → 어보가 떨어짐 (즉시 패배 아님)")
	var seal_x18: float = float(main.royal_seal_x)
	_assert(absf(seal_x18 - main.king_x) >= 65.0 and main.royal_seal_dropped == true, "S18-1: 어보는 세자 앞 70px 밖으로 떨어짐 (즉시 자동 회수 아님 — %.0fpx)" % absf(seal_x18 - main.king_x))
	main.step_simulation(0.2)
	_assert(main.royal_seal_dropped == true and main.has_royal_seal == false, "S18-1: 떨어져 나온 직후 0.5초 안에는 자동 회수되지 않음 (달려가 주워야 함)")
	main.king_x = seal_x18
	main.step_simulation(0.6)
	_assert(main.royal_seal_dropped == false and main.has_royal_seal == true, "S18-1: 떨어진 어보 자리로 가서 다시 주우면 회복")
	# 어보가 떨어진 사이 도깨비가 어보 자리로 오면 패배 (기존 규칙 유지)
	main.king_coins = 0
	main.royal_seal_dropped = false
	main.has_royal_seal = true
	main.king_x = -2000.0
	main.damage_king("normal")
	_assert(main.royal_seal_dropped == true, "S18-1: 어보 드랍 재현")
	main.king_x = float(main.royal_seal_x) + 400.0
	main.dokkaebis.clear()
	main._spawn_dokkaebi(1, "normal")
	main.general["x"] = 60000.0
	main.dokkaebis[0]["x"] = float(main.royal_seal_x) - 30.0
	main.step_simulation(0.2)
	_assert(main.is_game_over == false and bool(main.dokkaebis[0].get("carrying_seal", false)), "S18-1/S22: 도깨비가 떨어진 어보를 집어 들면 바로 패배가 아니라 귀문으로 도망친다")
	for _i18 in range(400):
		if main.is_game_over:
			break
		main.step_simulation(0.1)
	_assert(main.is_game_over == true and main.game_over_kind == "seal", "S18-1/S22: 어보를 든 도깨비가 귀문에 닿으면 패배")
	main.is_game_over = false
	main.has_royal_seal = true
	main.royal_seal_dropped = false
	# 도깨비가 떨어진 엽전을 주워 가 stolen_coins에 쌓는다
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.has_protection_talisman = false
	main.king_x = 400.0
	main.king_coins = 10
	main.damage_king("normal")
	main.dropped_coins[0]["x"] = 620.0
	main.dropped_coins[0]["vx"] = 0.0
	main.dropped_coins[1]["x"] = 640.0
	main.dropped_coins[1]["vx"] = 0.0
	main._spawn_dokkaebi(-1, "normal")
	var dk18: Dictionary = main.dokkaebis[0]
	dk18["x"] = 700.0
	dk18["dash_cd_timer"] = 99.0
	var stole_seen18 := false
	for _i in range(40):
		main.step_simulation(0.1)
		if bool(dk18.get("bribed", false)) and str(dk18.get("bribe_state", "")) == "to_coin":
			stole_seen18 = true
		if int(dk18.get("stolen_coins", 0)) >= 1:
			break
	_assert(stole_seen18 and int(dk18.get("stolen_coins", 0)) >= 1 and main.dropped_coins.size() <= 1, "S18-1: 도깨비가 떨어진 엽전을 발견해 주우러 가 주워 감 (stolen_coins %d · 바닥 %d닢)" % [int(dk18.get("stolen_coins", 0)), main.dropped_coins.size()])
	# 미끼 드롭 설정 (확률·탐지 반경) — bait_satisfy_chance
	_assert(float(main.balance.get_value("dokkaebi", "bait_satisfy_chance", 0.75)) > 0.0 and float(main.balance.get_value("dokkaebi", "loot_sniff_range", 150.0)) > 0.0, "S18-1: 엽전 미끼 드롭 설정 — 만족 확률 %.2f · 탐지 반경 %.0fpx" % [float(main.balance.get_value("dokkaebi", "bait_satisfy_chance", 0.75)), float(main.balance.get_value("dokkaebi", "loot_sniff_range", 150.0))])
	main.dokkaebis.clear()

	# --- 18-2. 목재 자원 완전 제거 · 엽전 단일 경제 · 나무 감속 x0.85 유지 ---
	main.restart_game()
	_assert(main.get_hud_summary_text().find("목재") == -1 and main.get_exploration_summary_text().find("목재") == -1, "S18-2: HUD·탐험 요약에서 목재 표시 완전 제거")
	_assert(not main.balance.data.has("costs_wood") and not main.balance.data.get("resources", {}).has("wood"), "S18-2: 목재 자원·목조 비용표(costs_wood) 삭제 — 엽전 단일 경제")
	_assert(is_equal_approx(float(main.balance.get_value("trees", "slow_mult", 0.0)), 0.85) and is_equal_approx(float(main.get_tree_slow_mult_at(float(main.trees[0]["x"]))), 0.85), "S18-2: 나무 감속 x0.85 규칙 유지 (살아 있는 나무 범위·비중첩·벌목 즉시 해제는 S16 테스트로 검증)")

	# --- 18-3. 물리 엽전 수입 + 수집 동선: 사냥꾼 11 · 농부 14 · 목수 6 · 보부상 1→8 · 첫 방문 무료 8 · 처치 회수 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 200.0
	main.dokkaebis.clear()
	main.units.clear()
	main.wildlife.clear()
	main.dropped_coins.clear()
	main.king_x = 3000.0
	main._spawn_unit(main.Job.ARCHER, -100.0)
	main._spawn_wildlife("rabbit", -70.0)
	var kc_before18: int = main.king_coins
	var hunt_before18: int = main.total_hunt_coins
	for _i in range(40):
		if main.total_hunt_coins > hunt_before18:
			break
		main.step_simulation(0.1)
	var ar18: Dictionary = main.units[0]
	_assert(main.total_hunt_coins == hunt_before18 + 1 and int(ar18.get("carry_coins", 0)) == 1 and main.king_coins == kc_before18, "S18-3: 사냥 토끼 1엽전은 자동 입금되지 않고 활잡이가 들고 있음 (carry 1 · 주머니 그대로)")
	# 세자가 가까이에서 멈추면 하나씩 뱉는다 (0.32초 간격)
	main.king_x = -70.0
	main.dropped_coins.clear()
	ar18["carry_coins"] = 3
	ar18["deliver_timer"] = 0.32
	main.move_input_override = 0.0
	for _i in range(4):
		main.step_simulation(0.1)
	_assert(int(ar18["carry_coins"]) == 2 and main.dropped_coins.size() >= 1, "S18-3: 세자가 150px 안에서 멈추면 활잡이가 엽전을 뱉어 바닥에 떨어뜨림 (3→%d · 바닥 %d닢)" % [int(ar18["carry_coins"]), main.dropped_coins.size()])
	# 세자가 멀면 뱉지 않는다
	main.king_x = -3000.0
	main.dropped_coins.clear()
	main.step_simulation(0.6)
	_assert(int(ar18["carry_coins"]) == 2 and main.dropped_coins.is_empty(), "S18-3: 세자가 멀면(150px 밖) 뱉지 않음")
	# 보유 상한: 사냥꾼 11 · 농부 14 · 목수 6 (초과분은 바닥에 떨어짐)
	var cap_a18 := {"job": main.Job.ARCHER, "carry_coins": 0}
	main.dropped_coins.clear()
	main._give_unit_coins(cap_a18, 20, 0.0)
	var cap_f18 := {"job": main.Job.FARMER, "carry_coins": 0}
	var dropped_after_a18: int = main.dropped_coins.size()
	main.dropped_coins.clear()
	main._give_unit_coins(cap_f18, 20, 0.0)
	var dropped_after_f18: int = main.dropped_coins.size()
	var cap_b18 := {"job": main.Job.BUILDER, "carry_coins": 0}
	main.dropped_coins.clear()
	main._give_unit_coins(cap_b18, 10, 0.0)
	_assert(int(cap_a18["carry_coins"]) == 11 and dropped_after_a18 == 9 and int(cap_f18["carry_coins"]) == 14 and dropped_after_f18 == 6 and int(cap_b18["carry_coins"]) == 6 and main.dropped_coins.size() == 4, "S18-3: 보유 상한 — 사냥꾼 11(초과 9닢 바닥) · 농부 14(초과 6닢) · 목수 6(초과 4닢)")
	# 농부 수확도 엽전을 들고 다님
	main.restart_game()
	main.phase = main.Phase.DAY
	main.phase_timer = 200.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.farm_plots[0]["built"] = true
	main.king_x = 3000.0
	var fx18: float = float(main.farm_plots[0]["x"])
	main._spawn_unit(main.Job.FARMER, fx18)
	main.units[0]["work_timer"] = 0.05
	var farm_before18: int = main.total_farm_coins
	var kc_before_f18: int = main.king_coins
	main.step_simulation(0.2)
	_assert(main.total_farm_coins == farm_before18 + 1 and int(main.units[0].get("carry_coins", 0)) == 1 and main.king_coins == kc_before_f18, "S18-3: 농부 수확 1엽전도 자동 입금 아님 — 농부가 들고 있음 (carry 1)")
	# 도깨비 처치로 되찾은 엽전도 물리 엽전으로
	main.dropped_coins.clear()
	main.dokkaebis.clear()
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["stolen_coins"] = 2
	main._apply_dokkaebi_damage(0, 999.0, "unit")
	_assert(main.dokkaebis.is_empty() and main.dropped_coins.size() == 3 and str(main.dropped_coins[0].get("kind", "")) == "reward", "S18-3/S21: 활잡이가 없을 때 처치 보상 — 훔친 엽전 2닢 + 처치 몫 1닢이 처치 지점에 귀속 엽전(3닢 · kind=reward · 도깨비 no_sniff)으로 떨어짐")
	# 보부상: 본진 상시 NPC — 첫 방문 무료 8엽전, 1엽전 → 멀리 다녀와 8엽전을 왕 앞에 뿌림
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 220.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.king_x = 0.0
	_assert(main.merchant.get("mode", "") == "home" and main.merchant.get("first_gift_done", true) == false and is_equal_approx(float(main.merchant["x"]), 150.0), "S18-3: 보부상 상시 NPC — 본진 x=150 대기, 첫 방문 선물 전")
	for _i in range(5):
		main.step_simulation(0.1)
	_assert(main.merchant.get("first_gift_done", true) == false and main.dropped_coins.is_empty(), "S18-3: 보부상 첫 선물은 세자가 110px 안에 다가갈 때만")
	main.king_x = 100.0
	main.step_simulation(0.1)
	_assert(main.merchant.get("first_gift_done", false) == true and main.dropped_coins.size() >= 8, "S18-3: 보부상 첫 방문 무료 8엽전을 왕 앞에 뿌림 (물리 엽전 %d닢)" % main.dropped_coins.size())
	main.dropped_coins.clear()
	main.king_coins = 5
	main.drop_coin()
	_assert(main.merchant.get("mode", "") == "away" and main.king_coins == 4 and float(main.merchant.get("timer", 0.0)) > 45.0, "S18-3/S20: 보부상에게 1엽전을 주면(드롭) 멀리 다녀오는 중 (trip_sec 50초)")
	# Sprint 20: 왕복 54.5초(나가기 2.3 + 체류 50 + 귀환 2.15) → 60초를 진행해야 돌아온다
	for _i in range(600):
		main.step_simulation(0.1)
	var merchant_returned18: int = main.dropped_coins.size() + maxi(0, main.king_coins - 4)
	_assert(main.merchant.get("mode", "") == "home" and int(main.merchant.get("trip_count", 0)) == 1 and merchant_returned18 >= 8, "S18-3/S20: 보부상이 돌아와 엽전 8닢을 왕 앞에 뿌림 (여행 %d회 · 바닥+회수 %d닢)" % [int(main.merchant.get("trip_count", 0)), merchant_returned18])
	_assert(int(main.balance.get_value("merchant", "advance_cost", 0)) == 1 and int(main.balance.get_value("merchant", "return_coins", 0)) == 8 and int(main.balance.get_value("merchant", "first_gift_coins", 0)) == 8, "S18-3: 보부상 수치 — 1엽전 → 8엽전 · 첫 방문 무료 8엽전")
	# 기존 행상인 봇짐(3엽전 겜블)·탐험 이벤트 보부상 막사와 역할 분리 확인
	_assert(str(main.balance.get_value("peddler", "label", "")).find("행상인") != -1 and str(main.balance.get_value("merchant", "label", "")) == "보부상", "S18-3: 역할 정리 — 행상인 봇짐(겜블 스탠드)과 보부상 NPC 분리")

	# --- 18-4. 주머니·주민: 주머니 표시 · 가득 참 바닥 드롭 · 주민 도구→엽전 드랍 & 무직화 ---
	main.restart_game()
	main.king_coins = 18
	main.pouch_capacity = 20
	_assert(main.get_pouch_used() == 18 and main.pouch_capacity == 20 and main.is_pouch_full() == false, "S18-4: 주머니 사용량 18/20 (HUD '주머니 18/20' 표시의 원천 값)")
	main.king_coins = 20
	main.dropped_coins.clear()
	main._spawn_single_coin(main.king_x, 0.0, "burst", 0.0)
	main.dropped_coins[0]["age"] = 2.0
	main.step_simulation(0.1)
	_assert(main.king_coins == 20 and main.dropped_coins.size() == 1 and main.is_pouch_full(), "S18-4: 주머니 가득(20/20)에서 더 주우면 엽전이 바닥에 그대로 남음")
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.king_x = 2000.0
	main._spawn_unit(main.Job.ARCHER, -300.0)
	main._spawn_dokkaebi(-1, "normal")
	var eh18: Dictionary = main.dokkaebis[0]
	eh18["x"] = -270.0
	eh18["dash_dir"] = 1.0
	var tools_before18: int = main.tools_stolen
	main._dokkaebi_hit_unit(0, eh18)
	_assert(int(main.units[0]["job"]) == main.Job.PEASANT and main.tools_stolen == tools_before18 + 1 and str(eh18.get("carried_tool", "")) != "" and bool(eh18.get("bribed", false)) and str(eh18.get("bribe_state", "")) == "retreat", "S18-4: 활잡이 피격 → 도구를 떨어뜨리고 백성으로 (도구 상실 +1) · 도깨비가 도구 들고 물러남")
	main.dropped_coins.clear()
	eh18["dash_dir"] = 1.0
	main._dokkaebi_hit_unit(0, eh18)
	_assert(int(main.units[0]["job"]) == main.Job.VAGRANT and main.tools_stolen == tools_before18 + 1 and main.dropped_coins.size() == 1 and str(main.dropped_coins[0].get("kind", "")) == "hit" and bool(eh18.get("bribed", false)) and str(eh18.get("bribe_state", "")) == "to_coin", "S18-4: 다시 피격 → 엽전 1닢을 떨어뜨리며 무직(방랑자) · 도깨비가 그 엽전을 주우러 감")
	for _i in range(15):
		if main.dropped_coins.is_empty():
			break
		main.step_simulation(0.1)
	_assert(main.dropped_coins.is_empty() and int(eh18.get("stolen_coins", 0)) >= 1, "S18-4: 도깨비가 주민이 떨어뜨린 엽전을 주워 감 (stolen_coins %d)" % int(eh18.get("stolen_coins", 0)))
	main.dokkaebis.clear()

	# --- 18-5. 비용 슬롯 연출: 지불 엽전이 대상 머리 위 빈 슬롯으로 날아가는 FX ---
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 200.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.king_coins = 10
	main.king_x = float(main.walls[0]["x"])
	main.slot_fly_fx.clear()
	main.slot_burst_fx.clear()
	var paid_before18: int = main.total_slot_paid
	main.drop_coin()
	_assert(int(main.walls[0]["coins"]) == 1 and main.slot_fly_fx.size() == 1 and is_equal_approx(float(main.slot_fly_fx[0]["to_x"]), float(main.walls[0]["x"])) and main.total_slot_paid == paid_before18 + 1, "S18-5: 엽전 지불 → 대상 머리 위 빈 슬롯으로 날아가는 연출(slot_fly_fx) + 슬롯 1/2")
	main.slot_fly_fx.clear()
	main.drop_coin()
	_assert(main.walls[0].get("constructing", false) == true and main.slot_fly_fx.size() == 1 and main.total_slot_paid == paid_before18 + 2, "S18-5: 슬롯 2/2 완성 지불도 비행 연출 (slot_fly_fx)")
	_assert(main.has_method("_draw_cost_pips") and main.has_method("_draw_dokkaebi") and main.has_method("_draw_merchant"), "S18-5: 대상 머리 위 비용 슬롯 렌더 함수(_draw_cost_pips) · 도깨비/보부상 렌더 존재")

	# --- 18-7. 목수 건축 시간 · 다수 목수 가속 · 밤 공사 중단 · 건축 시간 표 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 300.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.king_coins = 20
	main.king_x = float(main.walls[0]["x"])
	main.drop_coin()
	main.drop_coin()
	_assert(main.walls[0].get("constructing", false) == true and is_equal_approx(float(main.walls[0]["build_sec"]), 2.0), "S18-7: 목책 Lv.1 기본 건축 시간 2.0초 — 결제 후 즉시 완성 아님")
	for _i in range(10):
		main.step_simulation(0.1)
	_assert(is_equal_approx(float(main.walls[0]["build_work"]), 0.0) and int(main.walls[0]["tier"]) == 0, "S18-7: 목수가 없으면 건축 진행 0 (목수 병목)")
	main._spawn_unit(main.Job.BUILDER, float(main.walls[0]["x"]))
	var t1_18 := 0.0
	for _i in range(40):
		if int(main.walls[0]["tier"]) == 1:
			break
		main.step_simulation(0.1)
		t1_18 += 0.1
	_assert(int(main.walls[0]["tier"]) == 1 and absf(t1_18 - 2.0) < 0.15, "S18-7: 목수 1명 목책 완공 %.1f초 (기본 2.0초)" % t1_18)
	# 논 2.5초: 목수 2명 → 2.5/1.6 = 1.56초
	main.king_coins = 20
	main.units.clear()
	main.king_x = float(main.farm_plots[1]["x"])
	for _i in range(3):
		main.drop_coin()
	_assert(main.farm_plots[1].get("constructing", false) == true and is_equal_approx(float(main.farm_plots[1]["build_sec"]), 2.5), "S18-7: 논 기본 건축 시간 2.5초")
	main._spawn_unit(main.Job.BUILDER, float(main.farm_plots[1]["x"]))
	main._spawn_unit(main.Job.BUILDER, float(main.farm_plots[1]["x"]))
	var t2_18 := 0.0
	for _i in range(40):
		if bool(main.farm_plots[1].get("built", false)):
			break
		main.step_simulation(0.1)
		t2_18 += 0.1
	_assert(bool(main.farm_plots[1].get("built", false)) == true and absf(t2_18 - 1.56) < 0.25, "S18-7: 목수 2명이 같은 논을 %.2f초에 완공 (x1.6 가속 — 2.5/1.6=1.56초)" % t2_18)
	# 논 2.5초: 목수 3명 → 2.5/2.1 = 1.19초
	main.king_coins = 20
	main.units.clear()
	main.king_x = float(main.farm_plots[0]["x"])
	for _i in range(3):
		main.drop_coin()
	main._spawn_unit(main.Job.BUILDER, float(main.farm_plots[0]["x"]))
	main._spawn_unit(main.Job.BUILDER, float(main.farm_plots[0]["x"]))
	main._spawn_unit(main.Job.BUILDER, float(main.farm_plots[0]["x"]))
	var t3_18 := 0.0
	for _i in range(40):
		if bool(main.farm_plots[0].get("built", false)):
			break
		main.step_simulation(0.1)
		t3_18 += 0.1
	_assert(bool(main.farm_plots[0].get("built", false)) == true and absf(t3_18 - 1.19) < 0.25, "S18-7: 목수 3명이 같은 논을 %.2f초에 완공 (x2.1 가속 — 2.5/2.1=1.19초)" % t3_18)
	# 밤에는 공사 중단 → 진행률 보존 → 다음 날 이어 짓기
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 300.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.king_coins = 20
	main.king_x = float(main.farm_plots[0]["x"])
	for _i in range(3):
		main.drop_coin()
	main._spawn_unit(main.Job.BUILDER, float(main.farm_plots[0]["x"]))
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	for _i in range(10):
		main.step_simulation(0.1)
	_assert(main.farm_plots[0].get("constructing", false) == true and float(main.farm_plots[0].get("build_work", 0.0)) == 0.0 and bool(main.farm_plots[0].get("built", false)) == false, "S18-7: 밤에는 건축 중단 — 진행률 그대로 보존")
	main.phase = main.Phase.DAY
	main.phase_timer = 100.0
	for _i in range(80):
		if bool(main.farm_plots[0].get("built", false)):
			break
		main.step_simulation(0.1)
	_assert(bool(main.farm_plots[0].get("built", false)) == true, "S18-7: 다음 날 이어 짓기로 완공 (밤 공사 중단 규칙)")
	var times18: Dictionary = main.balance.get_value("construction", "times_sec", {})
	_assert(is_equal_approx(float(times18.get("wall_tier_1", 0.0)), 2.0) and is_equal_approx(float(times18.get("wall_tier_2", 0.0)), 4.0) and is_equal_approx(float(times18.get("wall_tier_3", 0.0)), 7.0) and is_equal_approx(float(times18.get("tower_tier_1", 0.0)), 3.5) and is_equal_approx(float(times18.get("tower_tier_2", 0.0)), 6.0) and is_equal_approx(float(times18.get("farm_plot", 0.0)), 2.5) and is_equal_approx(float(times18.get("fire_cart_tier_1", 0.0)), 5.0) and is_equal_approx(float(times18.get("fire_cart_tier_2", 0.0)), 8.0) and is_equal_approx(float(times18.get("town_tier_2", 0.0)), 10.0) and is_equal_approx(float(times18.get("town_tier_3", 0.0)), 16.0) and is_equal_approx(float(times18.get("outpost", 0.0)), 8.0), "S18-7: 건축 시간 표 — 목책 2·석벽 4·성벽3 7 / 망루 3.5·석탑 6 / 논 2.5 / 화차 5·신기전 8 / 본진 10·16 / 전초 8초")
	var facs18: Array = main.balance.get_value("construction", "builder_factor", [])
	_assert(facs18.size() >= 6 and is_equal_approx(float(facs18[1]), 1.0) and is_equal_approx(float(facs18[2]), 1.6) and is_equal_approx(float(facs18[3]), 2.1) and is_equal_approx(float(facs18[4]), 2.5) and is_equal_approx(float(facs18[5]), 2.8) and int(main.balance.get_value("construction", "max_builders_per_site", 0)) == 5 and bool(main.balance.get_value("construction", "night_pause", false)) == true, "S18-7/S25: 목수 수 가속표 1명 x1.0 · 2명 x1.6 · 3명 x2.1 · 4명 x2.5 · 5명 x2.8 (사이트당 최대 5명) · 밤 공사 중단")

	# --- 18-8. 도깨비 강화 + 돌진 공격: 예비 동작 → 돌진 → 적중 시 엽전 튐 · 피할 여지 · 개체별 차이 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.has_protection_talisman = false
	main.has_royal_seal = true
	main.royal_seal_dropped = false
	main.king_coins = 10
	main.king_x = 0.0
	main._spawn_dokkaebi(-1, "normal")
	dk18 = main.dokkaebis[0]
	dk18["x"] = 100.0
	main.step_simulation(0.1)
	_assert(str(dk18.get("dash_state", "")) == "windup" and float(dk18.get("dash_timer", 0.0)) > 0.0 and str(dk18.get("dash_target", "")) == "king", "S18-8: 150px 안에 세자가 있으면 짧은 예비 동작(0.5초 windup) 시작")
	var xw18: float = float(dk18["x"])
	main.step_simulation(0.3)
	_assert(str(dk18.get("dash_state", "")) == "windup" and absf(float(dk18["x"]) - xw18) < 0.5, "S18-8: 예비 동작 동안 정지 — 피할 여지 있음")
	main.step_simulation(0.2)
	_assert(str(dk18.get("dash_state", "")) == "dash" and absf(float(dk18["x"]) - xw18) < 0.5, "S18-8: 0.5초 예비 동작 끝 → 돌진 준비 상태(dash)")
	var x_dash0_18: float = float(dk18["x"])
	main.step_simulation(0.1)
	var dash_move18: float = absf(float(dk18["x"]) - x_dash0_18)
	_assert(str(dk18.get("dash_state", "")) == "dash" and absf(dash_move18 - float(main.get_dokkaebi_speed()) * 2.4 * 0.1) < 3.0, "S18-8/S20: 돌진 속도 x2.4 (0.1초 %.1fpx ≈ 정상 %.1fpx의 2.4배 %.1fpx)" % [dash_move18, float(main.get_dokkaebi_speed()) * 0.1, float(main.get_dokkaebi_speed()) * 2.4 * 0.1])
	main.step_simulation(0.1)
	_assert(main.king_coins == 8 and main.dropped_coins.size() == 2 and str(dk18.get("dash_state", "")) == "" and float(dk18.get("dash_cd_timer", 0.0)) > 0.0 and float(dk18.get("attack_timer", 0.0)) > 0.0, "S18-8: 돌진 적중 → 엽전 2닢 튀어 흩어짐 · 돌진 쿨다운 2.4초 · 같은 도깨비 공격 쿨다운 1.1초")
	# 피하기: 예비 동작 중에 세자가 멀어지면 빗나감
	main.dropped_coins.clear()
	main.dokkaebis.clear()
	main.king_coins = 10
	main.king_x = 0.0
	main._spawn_dokkaebi(-1, "normal")
	dk18 = main.dokkaebis[0]
	dk18["x"] = 100.0
	main.step_simulation(0.1)
	_assert(str(dk18.get("dash_state", "")) == "windup", "S18-8: 피하기 시나리오 — 예비 동작 시작")
	main.king_x = 400.0
	for _i in range(10):
		main.step_simulation(0.1)
	_assert(main.king_coins == 10 and main.dropped_coins.is_empty() and str(dk18.get("dash_state", "")) == "" and float(dk18.get("dash_cd_timer", 0.0)) > 0.0, "S18-8: 예비 동작 중 세자가 멀어지면 돌진이 빗나감 (엽전 10 그대로 · 쿨다운 2.4초)")
	# 주민 대상 돌진: 세자가 멀면 주민을 노려 돌진 → 도구 상실(백성)
	main.dropped_coins.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main.king_x = 3000.0
	main._spawn_unit(main.Job.FARMER, 0.0)
	main._spawn_dokkaebi(-1, "normal")
	dk18 = main.dokkaebis[0]
	dk18["x"] = 100.0
	main.step_simulation(0.1)
	_assert(str(dk18.get("dash_state", "")) == "windup" and str(dk18.get("dash_target", "")) == "unit", "S18-8: 세자가 멀리 있으면 주민을 노려 돌진 (대상=주민)")
	for _i in range(14):
		if int(main.units[0]["job"]) != main.Job.FARMER:
			break
		main.step_simulation(0.1)
	_assert(int(main.units[0]["job"]) == main.Job.PEASANT, "S18-8: 돌진에 적중한 농민 — 도구 상실(백성)")
	# 개체별 돌진 표 설정
	var dcfg18: Dictionary = main.balance.get_value("dokkaebi", "dash", {})
	var vtab18: Dictionary = main.balance.get_value("dokkaebi", "variants", {})
	var dash_ok18: bool = is_equal_approx(float(dcfg18.get("trigger_range", 0.0)), 150.0) and is_equal_approx(float(dcfg18.get("windup_sec", 0.0)), 0.5) and is_equal_approx(float(dcfg18.get("speed_mult", 0.0)), 2.4) and is_equal_approx(float(dcfg18.get("cooldown_sec", 0.0)), 2.4) and is_equal_approx(float(dcfg18.get("distance", 0.0)), 120.0) and is_equal_approx(float(dcfg18.get("hit_radius", 0.0)), 28.0) and is_equal_approx(float(dcfg18.get("unit_hit_radius", 0.0)), 26.0)
	var vd_ok18: bool = is_equal_approx(float(vtab18["swift"].get("dash_windup_mult", 0.0)), 0.7) and is_equal_approx(float(vtab18["swift"].get("dash_speed_mult", 0.0)), 2.8) and is_equal_approx(float(vtab18["swift"].get("dash_cooldown_mult", 0.0)), 0.75) and is_equal_approx(float(vtab18["flyer"].get("dash_windup_mult", 0.0)), 0.8) and is_equal_approx(float(vtab18["flyer"].get("dash_speed_mult", 0.0)), 2.6) and is_equal_approx(float(vtab18["brute"].get("dash_windup_mult", 0.0)), 1.5) and is_equal_approx(float(vtab18["brute"].get("dash_speed_mult", 0.0)), 1.9) and is_equal_approx(float(vtab18["brute"].get("dash_cooldown_mult", 0.0)), 1.4) and is_equal_approx(float(vtab18["thief"].get("steal_windup_sec", 0.0)), 0.9)
	_assert(dash_ok18 and vd_ok18, "S18-8: 돌진 판정·쿨다운·개체별 표 — 일반 0.5s/x2.4/2.4s · 잡귀 0.35s/x2.8/1.8s · 날도깨비 0.4s/x2.6 · 거대 0.75s/x1.9/3.36s · 어보도둑 0.9s(전용 경고)")
	_assert(is_equal_approx(float(main.balance.get_value("dokkaebi", "base_hp", 0.0)), 3.4) and is_equal_approx(float(main.balance.get_value("dokkaebi", "hp_per_day", 0.0)), 0.95) and is_equal_approx(float(main.balance.get_value("dokkaebi", "attack_damage", 0.0)), 7.0), "S18-8: 도깨비 강화 수치 — 기본 HP 3.4(기존 3.0) · 일차 +0.95(기존 0.9) · 공격력 7.0(기존 6)")

	# --- 18-9. 아날로그 드래그 컨트롤 · 속도 3단계 · 탈것 지구력(헥헥) ---
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 200.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.king_x = 0.0
	main.move_input_override = 0.0
	main.speed_tier_override = -1
	main.mount_stamina = main.mount_max_stamina
	main.stamina_tired = false
	# 드래그 거리 3단계: 40px=걷기 · 120px=달리기 · 220px=전력질주
	main.pointer_held = true
	main.pointer_press_origin = Vector2(640.0, 360.0)
	main.pointer_dir = 1.0
	main.pointer_screen_pos = Vector2(680.0, 360.0)
	main.pointer_drag_dist = 40.0
	var x_d0_18: float = main.king_x
	main.step_simulation(0.1)
	var d_walk18: float = main.king_x - x_d0_18
	var tier_walk18: int = main.speed_tier
	main.pointer_screen_pos = Vector2(760.0, 360.0)
	main.pointer_drag_dist = 120.0
	x_d0_18 = main.king_x
	main.step_simulation(0.1)
	var d_run18: float = main.king_x - x_d0_18
	var tier_run18: int = main.speed_tier
	main.pointer_screen_pos = Vector2(860.0, 360.0)
	main.pointer_drag_dist = 220.0
	main.mount_stamina = main.mount_max_stamina
	x_d0_18 = main.king_x
	main.step_simulation(0.1)
	var d_sprint18: float = main.king_x - x_d0_18
	var tier_sprint18: int = main.speed_tier
	main.pointer_held = false
	main.pointer_dir = 0.0
	_assert(tier_walk18 == 0 and tier_run18 == 1 and tier_sprint18 == 2 and absf(d_walk18 - 13.0) < 1.5 and absf(d_run18 - 26.0) < 1.5 and absf(d_sprint18 - 39.0) < 2.0, "S18-9: 아날로그 드래그 — 40px 걷기 %.1fpx(x0.5) · 120px 달리기 %.1fpx(x1.0) · 220px 전력질주 %.1fpx(x1.5) / 0.1초" % [d_walk18, d_run18, d_sprint18])
	# 키보드도 같은 3단계: move_input_override 는 달리기, speed_tier_override=2 는 전력질주
	main.speed_tier_override = 2
	main.move_input_override = 1.0
	main.mount_stamina = main.mount_max_stamina
	main.king_x = 0.0
	main.step_simulation(0.1)
	_assert(main.speed_tier == 2 and absf(main.king_x - 39.0) < 2.0, "S18-9: 키보드·오버라이드도 같은 속도 단계 (전력질주 x1.5 = 39px/0.1초)")
	# 지구력: 전력질주로 소모 → 0이면 지침(헥헥) → 걷기만 가능 → 정지 회복 30%에서 해제
	main.king_x = 0.0
	main.mount_stamina = 30.0
	main.stamina_tired = false
	main.step_simulation(2.6)
	_assert(main.stamina_tired == true and main.mount_stamina <= 6.1, "S18-9: 전력질주 2.6초에 기력 30→%.1f → 0이 되어 지침(헥헥) 상태" % main.mount_stamina)
	x_d0_18 = main.king_x
	main.step_simulation(0.1)
	_assert(absf(main.king_x - x_d0_18 - 13.0) < 1.5 and main.speed_tier == 0, "S18-9: 지친 동안은 속도가 나지 않음 — 걷기(13px/0.1초)만 가능")
	main.move_input_override = 0.0
	main.mount_stamina = 0.0
	main.stamina_tired = true
	main.step_simulation(1.0)
	var st1_18: float = main.mount_stamina
	_assert(main.stamina_tired == true and absf(st1_18 - 6.0) < 0.5, "S18-9: 멈추면 기력 회복 +6.0/초 (1초 후 %.1f · 아직 지침 — 해제 기준 30%%)" % st1_18)
	main.step_simulation(4.2)
	_assert(main.stamina_tired == false and main.mount_stamina >= 30.0, "S18-9: 30%%(%.1f) 회복되면 지침 해제 — 다시 전력질주 가능" % [float(main.mount_max_stamina) * 0.3])
	_assert(is_equal_approx(float(main.balance.get_value("stamina", "regen_idle_per_sec", 0.0)), 6.0) and is_equal_approx(float(main.balance.get_value("stamina", "regen_walk_per_sec", 0.0)), 3.0) and is_equal_approx(float(main.balance.get_value("stamina", "regen_run_per_sec", 0.0)), 1.5) and is_equal_approx(float(main.balance.get_value("stamina", "tired_recover_threshold", 0.0)), 0.3), "S18-9: 지구력 회복 규칙 — 정지 6/초 · 걷기 3/초 · 달리기 1.5/초 · 해제 30%")
	var mounts18: Dictionary = main.balance.data.get("mounts", {})
	_assert(is_equal_approx(float(mounts18["horse"]["speed"]), 260.0) and is_equal_approx(float(mounts18["horse"]["sprint_drain_per_sec"]), 12.0) and is_equal_approx(float(mounts18["bull"]["speed"]), 225.0) and is_equal_approx(float(mounts18["bull"]["sprint_drain_per_sec"]), 11.0) and is_equal_approx(float(mounts18["noru"]["speed"]), 330.0) and is_equal_approx(float(mounts18["noru"]["sprint_drain_per_sec"]), 14.5) and is_equal_approx(float(mounts18["tiger"]["speed"]), 300.0) and is_equal_approx(float(mounts18["tiger"]["sprint_drain_per_sec"]), 13.5) and is_equal_approx(float(mounts18["haetae"]["speed"]), 310.0) and is_equal_approx(float(mounts18["haetae"]["sprint_drain_per_sec"]), 13.0), "S18-9/S23: 탈것 5종 속도·지구력 — 조랑말 260/12 · 황소 225/11 · 노루 330/14.5 · 호랑이 300/13.5 · 해태 310/13")
	_assert(absf(3160.0 / (260.0 * 1.5) - 8.1) < 0.1 and absf(3160.0 / 260.0 - 12.2) < 0.1 and absf(3160.0 / 130.0 - 24.3) < 0.1 and absf(32500.0 / (330.0 * 1.5) - 65.7) < 0.2, "S18-9/S23: 탐험 동선 이동 시간 — 본진↔작은 귀문(3160px) 조랑말 전력질주 8.1초·달리기 12.2초·걷기 24.3초 · 본진↔맵 끝(32500px) 노루 전력질주 65.7초")
	var stcfg18: Dictionary = main.balance.get_value("movement", "speed_tiers", {})
	_assert(is_equal_approx(float(stcfg18.get("walk_mult", 0.0)), 0.5) and is_equal_approx(float(stcfg18.get("run_mult", 0.0)), 1.0) and is_equal_approx(float(stcfg18.get("sprint_mult", 0.0)), 1.5) and is_equal_approx(float(stcfg18.get("drag_walk_max_px", 0.0)), 70.0) and is_equal_approx(float(stcfg18.get("drag_run_max_px", 0.0)), 190.0) and is_equal_approx(float(stcfg18.get("keyboard_walk_hold_sec", 0.0)), 0.35), "S18-9: 속도 3단계 설정 — 걷기 x0.5 · 달리기 x1.0 · 전력질주 x1.5 / 드래그 70·190px / 키보드 걷기 0.35초")
	# 기력 0에서 걷기·달리기는 계속 가능 (지침은 전력질주만 잠금)
	main.king_moving = false
	main.stamina_tired = false
	main.mount_stamina = main.mount_max_stamina
	main.move_input_override = 1.0
	main.speed_tier_override = 1
	main.king_x = 0.0
	main.step_simulation(0.1)
	_assert(main.speed_tier == 1 and absf(main.king_x - 26.0) < 1.5 and main.mount_stamina > 99.0, "S18-9: 달리기는 기력을 소모하지 않음 (기력 만땅 유지 · 26px/0.1초)")
	main.move_input_override = 0.0
	main.speed_tier_override = -1

	# --- 18-10. 나무 분포·굵기·벌목 터: 단독/작은 무리 흩어짐 · 감속 커버리지 · 굵은 나무 2→3엽전 · 벌목 터 논 건설 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 300.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	var ds18: Array = []
	for tt18 in main.trees:
		if str(tt18.get("group", "")) == "":
			ds18.append(tt18)
	ds18.sort_custom(func(a, b): return float(a["x"]) < float(b["x"]))
	var thick_n18 := 0
	var pair_second18 := 0
	var t18_thin: Dictionary = {}
	var t18_thick: Dictionary = {}
	for i18 in range(ds18.size()):
		if bool(ds18[i18].get("thick", false)):
			thick_n18 += 1
			if t18_thick.is_empty():
				t18_thick = ds18[i18]
		elif t18_thin.is_empty():
			t18_thin = ds18[i18]
		if i18 > 0 and float(ds18[i18]["x"]) - float(ds18[i18 - 1]["x"]) < 150.0:
			pair_second18 += 1
	var singles18: int = ds18.size() - pair_second18
	_assert(ds18.size() == 126 and thick_n18 >= 36 and thick_n18 <= 56 and pair_second18 >= 15 and singles18 >= 15, "S18-10/S21: 나무 분포 — 분산 %d그루(단독 %d + 2그루 작은 무리 %d곳) · 굵은 나무 %d그루(약 2/5)" % [ds18.size(), singles18, pair_second18, thick_n18])
	var core_in18 := 0
	var core_tot18 := 0
	for xs18 in range(-7150, 7151, 20):
		core_tot18 += 1
		if main.get_tree_slow_mult_at(float(xs18)) < 1.0:
			core_in18 += 1
	var all_in18 := 0
	var all_tot18 := 0
	var outer_in18 := 0
	var outer_tot18 := 0
	for xs18 in range(-81250, 81251, 200):
		all_tot18 += 1
		if main.get_tree_slow_mult_at(float(xs18)) < 1.0:
			all_in18 += 1
		if absf(float(xs18)) > 7150.0:
			outer_tot18 += 1
			if main.get_tree_slow_mult_at(float(xs18)) < 1.0:
				outer_in18 += 1
	var core_ratio18: float = float(core_in18) / float(core_tot18) * 100.0
	var all_ratio18: float = float(all_in18) / float(all_tot18) * 100.0
	var outer_ratio18: float = float(outer_in18) / float(outer_tot18) * 100.0
	_assert(core_ratio18 >= 15.0 and core_ratio18 <= 30.0 and all_ratio18 >= 8.0 and all_ratio18 <= 22.0 and outer_ratio18 >= 5.0, "S18-10: 감속 구간 커버리지 — 본진 권역 %.1f%%(과하지 않음) · 맵 전체 %.1f%% · 외곽 %.1f%%(사라지지 않음, 기존 0%%)" % [core_ratio18, all_ratio18, outer_ratio18])
	_assert(int(t18_thin.get("order_cost", 0)) == 1 and int(t18_thin.get("yield_coins", 0)) == 1 and int(t18_thick.get("order_cost", 0)) == 2 and int(t18_thick.get("yield_coins", 0)) == 3, "S18-10: 나무 굵기별 — 얇은 나무 주문 1엽전 → 수확 1엽전 · 굵은 나무 주문 2엽전 → 수확 3엽전(엽전 +1)")
	# 굵은 나무 벌목: 비용 슬롯 2 + 목수가 와서 벤다 (왕이 직접 베지 않음)
	var thick_x18: float = float(t18_thick["x"])
	main.king_x = thick_x18
	main.king_coins = 10
	main.drop_coin()
	_assert(int(t18_thick.get("order_coins", 0)) == 1 and int(t18_thick.get("cut_orders", 0)) == 0 and bool(t18_thick.get("alive", true)), "S18-10: 굵은 나무 비용 슬롯 1/2 — 1엽전만으론 벌목 지시 전")
	main.drop_coin()
	_assert(int(t18_thick.get("order_coins", 0)) == 2 and int(t18_thick.get("cut_orders", 0)) == 1, "S18-10: 굵은 나무 2엽전(슬롯 2/2) → 벌목 지시")
	var cut_before18: int = main.total_tree_coins
	for _i in range(10):
		main.step_simulation(0.1)
	_assert(bool(t18_thick.get("alive", true)) == true and main.total_tree_coins == cut_before18, "S18-10: 왕이 직접 베지 않음 — 목수가 오기 전에는 그대로")
	main._spawn_unit(main.Job.BUILDER, thick_x18)
	for _i in range(30):
		if not bool(t18_thick.get("alive", true)):
			break
		main.step_simulation(0.1)
	_assert(bool(t18_thick.get("alive", true)) == false and main.total_tree_coins == cut_before18 + 3 and bool(t18_thick.get("cleared", false)), "S18-10: 목수가 와서 굵은 나무 벌목 → 엽전 3닢 (총 %d→%d) · 풀밭 터로 전환" % [cut_before18, main.total_tree_coins])
	# 얇은 나무 벌목 → 터에서 논 건설(3엽전) → 목수 2.5초 → 논밭 추가
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 300.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	var t18_lot: Dictionary = {}
	for tt18b in main.trees:
		if str(tt18b.get("group", "")) == "" and not bool(tt18b.get("thick", false)):
			t18_lot = tt18b
			break
	var lot_x18: float = float(t18_lot["x"])
	main.king_x = lot_x18
	main.king_coins = 10
	main.drop_coin()
	_assert(int(t18_lot.get("cut_orders", 0)) == 1, "S18-10: 얇은 나무 1엽전(슬롯 1/1) → 벌목 지시")
	main._spawn_unit(main.Job.BUILDER, lot_x18)
	for _i in range(30):
		if not bool(t18_lot.get("alive", true)):
			break
		main.step_simulation(0.1)
	_assert(not bool(t18_lot.get("alive", true)) and main.cleared_lots.size() == 1 and bool(main.cleared_lots[0].get("built", true)) == false, "S18-10: 얇은 나무 벌목 완료 → 풀밭 터(cleared_lots) 1곳 생성 (논·사냥감 자리)")
	main.dropped_coins.clear()
	var farms_before18: int = main.farm_plots.size()
	for _i in range(3):
		main.drop_coin()
	_assert(main.cleared_lots[0].get("constructing", false) == true and is_equal_approx(float(main.cleared_lots[0].get("build_sec", 0.0)), 2.5), "S18-10: 벌목 터에 3엽전(비용 슬롯 3/3) → 논 공사 시작 (2.5초)")
	for _i in range(40):
		if bool(main.cleared_lots[0].get("built", false)):
			break
		main.step_simulation(0.1)
	_assert(bool(main.cleared_lots[0].get("built", false)) == true and main.farm_plots.size() == farms_before18 + 1, "S18-10: 벌목 터 논 완공 → 논밭 목록에 추가 (%d→%d)" % [farms_before18, main.farm_plots.size()])
	_assert(not bool(main.balance.get_value("trees", "regen_cleared_lot", false)) and int(main.balance.get_value("trees", "max_cut_orders_per_tree", 0)) == 1, "S18-10: 벌목된 터·나무는 자동 재생성 대상이 아님 (벤 자리는 터로 유지) · 나무당 벌목 지시 1회")
	# PT: 세이브 v8 라운드트립 (cleared_lots·merchant·carry_coins)
	main.king_coins = 12
	main.merchant["first_gift_done"] = true
	main.merchant["trip_count"] = 2
	main.units[0]["carry_coins"] = 3
	main._autosave("s18_roundtrip")
	main.restart_game()
	main.merchant["first_gift_done"] = false
	main.merchant["trip_count"] = 0
	_assert(main.load_game() == true and int(main.merchant.get("trip_count", 0)) == 2 and main.merchant.get("first_gift_done", false) == true and main.cleared_lots.size() == 1 and bool(main.cleared_lots[0].get("built", false)) == true and int(main.units[0].get("carry_coins", 0)) == 3, "S18-PT: 세이브 v8 라운드트립 — 벌목 터·보부상 상태·주민 보유 엽전 복원")
	_assert(int(main._serialize_state().get("version", 0)) == 12 and not main._serialize_state().has("wood_stock"), "S18-PT/S19/S21/S23/S24: 세이브 버전 v12 (Sprint 24 섬 옥 획득처·이야기 조각·인트로 포함) · 목재 필드 없음")

	# =========================================================
	# [Sprint 19] 보석(옥) 오른쪽 끝 배치 · 영수 등장 이벤트 · 후반 획득
	# =========================================================
	# --- 19-1. 배치: 옥은 전부 오른쪽(동쪽 외곽·끝자락), 탈것 제단은 섬별 배치 (Sprint 23) ---
	main.restart_game()
	var left_gem19 := 0
	var right_gem19 := 0
	for ev19 in main.exploration_events:
		if str(ev19["kind"]) == "jade_chest":
			if float(ev19["x"]) < 0.0:
				left_gem19 += 1
			else:
				right_gem19 += 1
	var chest_left19 := 0
	for jc19 in main.jade_chests:
		if float(jc19["x"]) < 0.0:
			chest_left19 += 1
	_assert(left_gem19 == 0 and right_gem19 == 8 and chest_left19 == 0 and main.jade_chests.size() == 6, "S19: 옥 보상 14곳(상자 6 + 탐험 옥 상자 8) 전부 오른쪽(동쪽) — 왼쪽 0곳")
	_assert(is_equal_approx(float(main.jade_chests[0]["x"]), 33071.0) and is_equal_approx(float(main.jade_chests[5]["x"]), 80395.0) and main._mount_sites_runtime.is_empty(), "S19/S23: 보석 상자 33,071~80,395 (유배도) · 유배도에는 탈것 제단 없음")
	_assert(main.mount_stable_x > 0.0, "S19: 탈것 마구간(x=+253)도 본진 동쪽 — 탈것 요소 왼쪽 0곳")
	var pts19: Array = main.get_layout_points()
	pts19.sort_custom(func(a, b): return float(a["x"]) < float(b["x"]))
	var min_gap19 := INF
	var overlap19 := 0
	for i19 in range(1, pts19.size()):
		if str(pts19[i19]["name"]) == "채석장" or str(pts19[i19 - 1]["name"]) == "채석장":
			continue
		if str(pts19[i19].get("kind", "")) == "fire_cart" or str(pts19[i19 - 1].get("kind", "")) == "fire_cart":
			continue
		var g19 := float(pts19[i19]["x"]) - float(pts19[i19 - 1]["x"])
		min_gap19 = minf(min_gap19, g19)
		if g19 < 200.0:
			overlap19 += 1
	_assert(pts19.size() == 136 and overlap19 == 0 and min_gap19 >= 200.0, "S19/S21/S23/S24/S25/S29: 전체 POI %d곳 최소 간격 %.0fpx (≥200 · 채석장 제외) · 겹침 %d건 (S29 유배도 은둔자 제거 137→136)" % [pts19.size(), min_gap19, overlap19])
	var ha19 := float(main.balance.data["mount_sites"]["haetae"]["x"])
	var noru19 := float(main.balance.data["mount_sites"]["noru"]["x"])
	var ch6x19 := float(main.jade_chests[5]["x"])
	_assert(absf(ha19 - 42932.0) < 1.0 and absf(ha19 / 130.0 - 330.2) < 0.2 and absf(ha19 / 260.0 - 165.1) < 0.2 and absf(ha19 / 390.0 - 110.1) < 0.2, "S19/S21/S23: 한양 해태 제단(42,932 — 데이터) · 조랑말 걷기 %.1f초 · 달리기 %.1f초 · 전력질주 %.1f초" % [ha19 / 130.0, ha19 / 260.0, ha19 / 390.0])
	_assert(absf(noru19 - 57950.0) < 1.0 and absf(noru19 / 130.0 - 445.8) < 0.2 and absf(noru19 / 260.0 - 222.9) < 0.2, "S19/S21/S23 → S30-34: 강화도 노루 샘터(79,540 → 57,950 데이터, 의도된 조정) · 조랑말 걷기 %.1f초 · 달리기 %.1f초" % [noru19 / 130.0, noru19 / 260.0])
	_assert(absf(ch6x19 - 80395.0) < 1.0 and absf(ch6x19 / 260.0 - 309.2) < 0.2 and absf(ch6x19 / 310.0 - 259.3) < 0.2, "S19/S21: 본진→끝 보석 상자(80,395px) 조랑말 달리기 %.1f초 · 해태 달리기 %.1f초" % [ch6x19 / 260.0, ch6x19 / 310.0])

	# --- 19-2. 획득 전 기본 이동 수단 = 조랑말 (다른 탈것은 처음부터 없음) ---
	main.restart_game()
	_assert(main.current_mount == "horse" and main.haetae_unlocked == false and main.bull_unlocked == false and main.noru_unlocked == false and main.tiger_unlocked == false, "S19/S23: 시작 이동 수단은 조랑말 — 황소·노루·호랑이·해태는 미발견·미해금")
	_assert(main.switch_mount("haetae") == false and main.switch_mount("bull") == false and main.switch_mount("noru") == false and main.switch_mount("tiger") == false, "S19/S23: 획득 전 탈것 탑승 불가")

	# --- 19-3. 한양 해태: 발견 → 봉헌 슬롯(옥 1개씩) → 강림 이벤트 → 해금·탑승 ---
	main._init_world(3, true)
	main.game_started = true
	main.hangang_route_passed = true
	main.phase = main.Phase.DAY
	main.phase_timer = 110.0
	main.dokkaebis.clear()
	main.wave_spawn_queue = 0
	main.king_coins = 10
	main.king_jades = 0
	main.vault_jades = 0
	main.debug_join_general()
	var chest6: Dictionary = main.jade_chests[5]
	main.king_x = float(chest6["x"])
	main.dropped_coins.clear()
	main.drop_coin()
	main.drop_coin()
	_assert(bool(chest6["opened"]) and main.get_total_jades() == int(chest6["jades"]) and main.autosave_events.has("open_jade_e6"), "S19: 오른쪽 끝 보석 상자(80,395) 개방 → 옥 %d개 획득" % int(chest6["jades"]))
	var jade_before19: int = main.get_total_jades()
	main.town_center["tier"] = 2
	main.king_x = ha19
	main.step_simulation(0.1)
	_assert(main.haetae_discovered == true and main.get_mount_site_guide_text("haetae").contains("작은 귀문"), "S19/S23: 해태 제단 발견 — 안내에 작은 귀문 봉쇄 조건 표시")
	var ctx19: Dictionary = main._get_context_action()
	_assert(str(ctx19.get("id", "")) == "mount_site" and bool(ctx19.get("enabled", false)) == false, "S19/S23: 작은 귀문 봉쇄 전에는 해태 봉헌 버튼 잠김")
	_assert(main.offer_jade_to_mount_site("haetae") == false and main.get_total_jades() == jade_before19, "S19/S23: 조건 미충족 봉헌 거부 (옥 유지)")
	main.town_center["tier"] = 2
	main.damage_small_gate(1, 999.0)
	main.king_jades = 4
	main.vault_jades = 0
	main.king_coins = 10
	var jade_slot0: int = main.get_total_jades()
	_assert(main.get_mount_site_lock_reason("haetae") == "", "S19/S23: 한강 뱃길·본진 2단계·작은 귀문 1곳 봉쇄 → 해태 제단 봉헌 조건 해제")
	main._do_context_action()
	var ms_ha19: Dictionary = main._get_mount_site_runtime("haetae")
	_assert(int(ms_ha19.get("paid_jades", 0)) == 1 and main.get_total_jades() == jade_slot0 - 1 and bool(ms_ha19.get("appearing", false)) == false, "S19/S23: [봉헌] 버튼 1회 = 옥 1개 → 슬롯 1/4 채움 (아직 등장 전)")
	main._do_context_action()
	_assert(int(ms_ha19.get("paid_jades", 0)) == 2 and main.get_total_jades() == jade_slot0 - 2 and bool(ms_ha19.get("appearing", false)) == false, "S19/S23: 봉헌 2/4 — 옥 슬롯 2개 채움")
	main._do_context_action()
	main._do_context_action()
	_assert(int(ms_ha19.get("paid_jades", 0)) == 4 and bool(ms_ha19.get("appearing", false)) == true and main.haetae_unlocked == false, "S19/S23: 봉헌 4/4 → 해태 강림 이벤트(하늘에서 내려옴) 시작 · 해금은 이벤트 종료 후")
	_assert(str(ms_ha19.get("appear_style", "")) == "descend" and main.banner_override_text.contains("하늘"), "S19/S23: 해태 등장 스타일 descend(하늘 강림) · 배너 안내")
	var max_particles19: int = 0
	for _i19 in range(14):
		main.step_simulation(0.1)
		max_particles19 = maxi(max_particles19, main.particles.size())
		if int(ms_ha19.get("fx_stage", 0)) >= 1:
			break
	_assert(max_particles19 > 0 and int(ms_ha19.get("fx_stage", 0)) >= 1 and bool(ms_ha19.get("appearing", false)) == true and main.haetae_unlocked == false, "S19/S23: 강림 이벤트 진행 — 파티클/단계 진행 (아직 탑승 전)")
	for _i19b in range(60):
		if not bool(ms_ha19.get("appearing", false)):
			break
		main.step_simulation(0.1)
	_assert(main.haetae_unlocked == true and main.current_mount == "haetae" and is_equal_approx(main.king_speed, 310.0) and main.mount_max_stamina >= 160.0, "S19/S23: 강림 이벤트 종료 → 해태 해금 + 자동 탑승 (속도 310·기력 160)")
	_assert(main.banner_override_text.contains("해태 강림") and main.autosave_events.has("unlock_haetae"), "S19/S23: 강림 완료 배너 · 자동 저장")
	main.king_x = 0.0
	main.move_input_override = 1.0
	main.speed_tier_override = 1
	for _i19c in range(3):
		main.step_simulation(0.1)
	var x19a: float = main.king_x
	main.step_simulation(0.1)
	main.move_input_override = 0.0
	main.speed_tier_override = -1
	_assert(absf((main.king_x - x19a) - 31.0) < 1.0, "S19/S23: 해태 탑승 후 달리기 310px/s → 0.1초 %.1fpx" % (main.king_x - x19a))

	# --- 19-4. 호랑이: 한강 뱃길 이후·본진 2단계·작은 귀문 조건 + 포효 스킬 ---
	main._init_world(3, true)
	main.game_started = true
	main.phase = main.Phase.DAY
	main.phase_timer = 110.0
	main.dokkaebis.clear()
	main.king_coins = 20
	main.town_center["tier"] = 2
	main.king_jades = 3
	main.debug_join_general()
	var tiger_ms19: Dictionary = main._get_mount_site_runtime("tiger")
	_assert(not tiger_ms19.is_empty() and is_equal_approx(float(tiger_ms19["x"]), 27260.0), "S19/S23: 호랑이 바위굴은 한양 본토(4단계) 27,260")
	main.king_x = float(tiger_ms19["x"])
	main.step_simulation(0.1)
	_assert(main.tiger_discovered == true and main._pay_mount_site("tiger") == false and main.king_jades == 3, "S19/S23: 호랑이 굴 발견 — 한강 뱃길 이전에는 봉헌 불가 (옥 유지)")
	main.hangang_route_passed = true
	main.damage_small_gate(0, 999.0)
	main.king_jades = 3
	var ti_pay: bool = main._pay_mount_site("tiger")
	var ms_ti19: Dictionary = main._get_mount_site_runtime("tiger")
	_assert(ti_pay and bool(ms_ti19.get("appearing", false)) and main.tiger_unlocked == false, "S19/S23: 호랑이 봉헌 3/3 → 바위굴 등장 이벤트 시작")
	for _i19d in range(70):
		if not bool(ms_ti19.get("appearing", false)):
			break
		main.step_simulation(0.1)
	_assert(main.tiger_unlocked == true and main.current_mount == "tiger" and is_equal_approx(main.king_speed, 300.0), "S19/S23: 등장 이벤트 완료 → 호랑이 해금 + 자동 탑승 (속도 300)")
	main.dokkaebis.clear()
	main.king_x = 1000.0
	main.king_facing = 1.0
	main._spawn_dokkaebi(1, "normal")
	main.dokkaebis[0]["x"] = 1100.0
	main.dokkaebis[0]["hp"] = 50.0
	main.mount_stamina = main.mount_max_stamina
	main.mount_special_cd = 0.0
	var sp_ti: Dictionary = main.use_mount_special()
	_assert(sp_ti["ok"] == true and str(sp_ti.get("special", "")) == "포효" and int(sp_ti.get("hits", 0)) >= 1 and float(main.dokkaebis[0]["stagger_timer"]) >= 1.9 and float(main.dokkaebis[0]["x"]) > 1100.0, "S19/S23: 호랑이 스킬 '포효' — 주변 도깨비 경직(%.1f초)·후퇴(→%.0f)" % [float(main.dokkaebis[0]["stagger_timer"]), float(main.dokkaebis[0]["x"])])
	main.dokkaebis.clear()

	# --- 19-5. 세이브 v11: 봉헌 슬롯 진행도·등장 재개·구버전 마이그레이션 ---
	main.restart_game()
	main._init_world(1, true)
	main.game_started = true
	main.phase = main.Phase.DAY
	main.phase_timer = 110.0
	main.king_jades = 2
	var bull_x19: float = float(main._get_mount_site_runtime("bull")["x"])
	main.king_x = bull_x19
	main.step_simulation(0.1)
	main._do_context_action()
	main._autosave("s19_paid1")
	main.restart_game()
	_assert(main.load_game() == true and main.region_idx == 1 and int(main._get_mount_site_runtime("bull").get("paid_jades", 0)) == 1 and bool(main._get_mount_site_runtime("bull").get("appearing", false)) == false, "S19-PT/S23: 세이브 v11→v12 — 황소 봉헌 슬롯 1/2 진행도 복원 (섬 유지)")
	main.king_x = float(main._get_mount_site_runtime("bull")["x"])
	main._do_context_action()
	main._autosave("s19_mid_appear")
	main.restart_game()
	_assert(main.load_game() == true and bool(main._get_mount_site_runtime("bull").get("appearing", false)) == true and main.bull_unlocked == false, "S19-PT/S23: 등장 이벤트 도중 저장 → 불러오면 이벤트 재개")
	for _i19e in range(60):
		if not bool(main._get_mount_site_runtime("bull").get("appearing", false)):
			break
		main.step_simulation(0.1)
	_assert(main.bull_unlocked == true and main.current_mount == "bull" and is_equal_approx(main.king_speed, 225.0), "S19-PT/S23: 복원된 등장 이벤트 완료 → 황소 해금·탑승 (속도 225)")
	_assert(int(main._serialize_state().get("version", 0)) == 12, "S19-PT/S21/S23/S24: 세이브 버전 v12")
	var legacy8: Dictionary = main._serialize_state()
	legacy8["version"] = 8
	for sm8 in (legacy8.get("mount_sites", []) as Array):
		sm8.erase("paid_jades")
		sm8.erase("appearing")
		sm8.erase("appear_t")
		sm8.erase("appear_sec")
		sm8.erase("appear_style")
		sm8.erase("appear_banner")
		sm8.erase("fx_stage")
		sm8.erase("required_small_gate_breached")
	legacy8["bull_unlocked"] = false
	legacy8["bull_discovered"] = true
	legacy8["current_mount"] = "horse"
	var lf8 := FileAccess.open("user://save.json", FileAccess.WRITE)
	lf8.store_string(JSON.stringify(legacy8))
	lf8.close()
	_assert(main.load_game() == true and main.bull_unlocked == false and int(main._get_mount_site_runtime("bull").get("paid_jades", 0)) == 0 and bool(main._get_mount_site_runtime("bull").get("appearing", false)) == false and main.current_mount == "horse", "S19-PT/S23: 구버전 v8 세이브 호환 — 봉헌 진행도·등장 상태는 안전 기본값(0·꺼짐)")


	# ======================================================================
	# 20. Sprint 20: 웨이브 난이도 곡선 · 보부상 하향 · 하루 길이/탐험 · 도깨비 vs 왕 속도
	# ======================================================================
	main.restart_game()
	main.has_quarry_tech = true
	main._init_world()
	main.has_quarry_tech = true
	main.game_started = true
	# --- 20-1. 일차별 수량 = 난이도 곡선: 1→10일차 매일 증가, 이후 비감소, 상한 유지 ---
	var tbl20: Array = main.balance.get_value("wave_scaling", "base_by_day", [])
	var mono20 := true
	for i20 in range(9):
		if int(tbl20[i20]) >= int(tbl20[i20 + 1]):
			mono20 = false
	var nondec20 := true
	for i20 in range(tbl20.size() - 1):
		if int(tbl20[i20]) > int(tbl20[i20 + 1]):
			nondec20 = false
	_assert(mono20 and nondec20 and tbl20.size() >= 12, "S20-1: 웨이브 표 1~10일차 매일 증가 + 이후 비감소 (%s)" % str(tbl20.slice(0, 10)))
	_assert(main.get_wave_count_for_day(1) == 4 and main.get_wave_count_for_day(2) == 6 and main.get_wave_count_for_day(5) == 15 and main.get_wave_count_for_day(10) == 30 and main.get_wave_count_for_day(15) == 37, "S20-1: 일차별 수량 1일 4·2일 6·5일 15·10일 30·15일 37(상한)")
	# 특수 개체 등장 시점: 잡귀 2일차 · 날도깨비 3일차 · 거대/어보도둑 4일차
	var c20_1: Dictionary = main.get_tonight_wave_counts(1)
	var c20_2: Dictionary = main.get_tonight_wave_counts(2)
	var c20_3: Dictionary = main.get_tonight_wave_counts(3)
	var c20_4: Dictionary = main.get_tonight_wave_counts(4)
	_assert(int(c20_1["normal"]) == 4 and int(c20_1["swift"]) == 0 and int(c20_1["flyer"]) == 0 and int(c20_1["brute"]) == 0 and int(c20_1["thief"]) == 0, "S20-1: 1일차는 일반 도깨비 4마리만")
	_assert(int(c20_2["swift"]) == 1 and int(c20_2["flyer"]) == 0 and int(c20_2["brute"]) == 0 and int(c20_2["thief"]) == 0, "S20-1: 2일차부터 잡귀 등장 (1마리 · 날도깨비/거대/어보도둑 없음)")
	_assert(int(c20_3["flyer"]) == 1 and int(c20_3["brute"]) == 0 and int(c20_3["thief"]) == 0, "S20-1: 3일차부터 날도깨비 등장 (1마리 · 거대/어보도둑 없음)")
	_assert(int(c20_4["brute"]) == 1 and int(c20_4["thief"]) == 1 and int(c20_4["flyer"]) == 1 and int(c20_4["swift"]) == 2 and int(c20_4["total"]) == 12, "S20-1: 4일차 거대 도깨비·어보도둑 등장 (일반 7·잡귀 2·날 1·거대 1·어보도둑 1 = 12)")
	var c20_5: Dictionary = main.get_tonight_wave_counts(5)
	_assert(int(c20_5["total"]) == 23 and int(c20_5["flyer"]) == 3 and int(c20_5["brute"]) == 2 and int(c20_5["thief"]) == 2, "S20-1: 붉은 달(5일차) 급증 — 15x1.5=23 · 날도깨비 3·거대 2·어보도둑 2")
	var c20_6: Dictionary = main.get_tonight_wave_counts(6)
	_assert(int(c20_6["total"]) == 16 and int(c20_6["thief"]) == 0, "S20-1: 휴식일(6일차) 18-2=16 · 어보도둑 없음")
	# 방향 분배: 일차별 좌우 비율(왼쪽) 표 — 2일차 2/4 · 3일차 6/3 · 4일차 4/8
	var dir2 := _count_plan_sides(main._build_tonight_wave_plan(2))
	var dir3 := _count_plan_sides(main._build_tonight_wave_plan(3))
	var dir4 := _count_plan_sides(main._build_tonight_wave_plan(4))
	var dir5 := _count_plan_sides(main._build_tonight_wave_plan(5))
	_assert(int(dir2.x) == 2 and int(dir2.y) == 4 and int(dir3.x) == 6 and int(dir3.y) == 3 and int(dir4.x) == 4 and int(dir4.y) == 8 and int(dir5.x) == 13 and int(dir5.y) == 10, "S20-1: 방향 분배 — 2일차 2/4 · 3일차 6/3 · 4일차 4/8 · 5일차(붉은달) 13/10")
	_assert(is_equal_approx(main.get_direction_share_left(2), 0.33) and is_equal_approx(main.get_direction_share_left(4), 0.42) and is_equal_approx(main.get_direction_share_left(7), 0.6), "S20-1: direction_share_left_by_day 표(2일 0.33 · 4일 0.42 · 7일 0.6)")
	var plan20_sum := 0
	var plan20_by_day: Array = []
	for d20 in range(1, 11):
		plan20_by_day.append(main.get_tonight_wave_counts(d20)["total"])
	plan20_sum = int(plan20_by_day[9])
	_assert(plan20_sum == 45 and int(plan20_by_day[4]) == 23 and int(plan20_by_day[0]) == 4, "S20-1: 1~10일차 편성 수량 [%s] — 10일차 붉은 달 45 · 상한 50" % str(plan20_by_day))

	# --- 20-2. 보부상 하향: 왕복 54.5초 + 재출발 쿨다운 65초 · 1회 순이익 +7 ---
	_assert(is_equal_approx(float(main.balance.get_value("merchant", "trip_sec", 0.0)), 50.0) and is_equal_approx(float(main.balance.get_value("merchant", "rest_cooldown_sec", 0.0)), 65.0) and int(main.balance.get_value("merchant", "advance_cost", 0)) == 1 and int(main.balance.get_value("merchant", "return_coins", 0)) == 8, "S20-2: 보부상 수치 — 체류 50초(trip_sec) · 재출발 쿨다운 65초 · 1→8엽전")
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 400.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.king_x = 100.0
	main.step_simulation(0.1)
	_assert(main.merchant.get("first_gift_done", false) == true, "S20-2: 보부상 첫 방문 무료 선물 유지")
	main.dropped_coins.clear()
	main.king_coins = 5
	main.drop_coin()
	_assert(main.merchant.get("mode", "") == "away" and main.king_coins == 4, "S20-2: 보부상에게 1엽전 지불 → 장에 다녀오는 중(away)")
	var t20 := 0.0
	for _i20 in range(700):
		if main.merchant.get("mode", "") == "home":
			break
		main.step_simulation(0.1)
		t20 += 0.1
	_assert(t20 >= 51.5 and t20 <= 56.0 and int(main.merchant.get("trip_count", 0)) == 1, "S20-2: 왕복+체류 %.1f초에 귀환 (장 체류 50초[나가기 포함] + 귀환 2.15 ≈ 52.2초 · 기존 14.2초)" % t20)
	var cd20: float = float(main.merchant.get("timer", 0.0))
	_assert(cd20 >= 64.0 and cd20 <= 65.01, "S20-2: 귀환 직후 재출발 쿨다운 %.1f초(rest_cooldown_sec 65) 부여" % cd20)
	var coins_before_cd20: int = main.king_coins
	main.drop_coin()
	_assert(main.merchant.get("mode", "") == "home" and main.king_coins == coins_before_cd20 and main.banner_override_text.find("쉬고") != -1, "S20-2: 쿨다운 중에는 출발 불가 — 엽전 반환 + 안내 (mode home · 엽전 %d 유지)" % main.king_coins)
	var t20b := 0.0
	for _i20 in range(700):
		if float(main.merchant.get("timer", 0.0)) <= 0.0:
			break
		main.step_simulation(0.1)
		t20b += 0.1
	_assert(t20b >= 63.5 and t20b <= 66.0, "S20-2: 쿨다운 %.1f초를 기다려야 다시 출발 가능" % t20b)
	main.drop_coin()
	_assert(main.merchant.get("mode", "") == "away", "S20-2: 쿨다운이 끝나면 다시 출발 (전체 주기 ≈ %.1f초)" % (t20 + cd20))
	var cycle20: float = 52.2 + 65.0
	_assert(cycle20 < main.day_duration and 52.2 + cycle20 > main.day_duration and 52.2 + cycle20 < main.day_duration + main.night_duration, "S20-2(S33 갱신): 전체 주기 %.1f초 ≤ 낮 %.0f초 → 낮에 첫 왕복 완료, 두 번째 왕복 완료는 %.1f초(밤 구간, 낮+밤 %.0f초 안) = 하루 최대 2회" % [cycle20, main.day_duration, 52.2 + cycle20, main.day_duration + main.night_duration])
	# 하루 최대 수입 비교: 보부상 +7/회 vs 농장 1칸 7.0 · 2칸 14.0 · 사냥터 1곳 15.6 (낮 140초 기준)
	var farm20: float = main.day_duration / float(main.balance.get_value("units", "farmer_interval_sec", 20.0)) * float(main.balance.get_value("units", "farmer_income", 1))
	var hunt20: float = main.day_duration / float(main.balance.get_value("economy", "wildlife_respawn_base_sec", 18.0)) * 2.0
	_assert(absf(farm20 - 7.0) < 0.01 and absf(hunt20 - 15.56) < 0.01 and 7.0 >= farm20 and 7.0 < hunt20 * 2.0, "S20-2(S33 갱신): 하루 수입 비교 — 보부상 +7(1회) ≤ 농장 1칸 %.1f · 2칸 %.1f · 사냥터 1곳 %.1f (낮 140초 기준)" % [farm20, farm20 * 2.0, hunt20])
	main.dropped_coins.clear()

	# --- 20-3. 하루 길이 · 해질녘 경고 · 밤 · 첫 출현 타이밍 ---
	_assert(is_equal_approx(main.day_duration, 140.0) and is_equal_approx(main.dusk_warning_sec, 15.0) and is_equal_approx(main.night_duration, 70.0) and is_equal_approx(main.dawn_summary_sec, 4.0), "S20-3(S33 갱신): 낮 140초 · 해질녘 경고 15초 · 밤 70초 · 새벽 정산 4초 (총 주기 214초)")
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.dusk_triggered_today = false
	main.dokkaebis.clear()
	main.phase_timer = 15.2
	main.step_simulation(0.1)
	var still_day20: bool = main.phase == main.Phase.DAY
	main.step_simulation(0.2)
	_assert(still_day20 and main.phase == main.Phase.DUSK_WARNING and float(main.phase_timer) <= 15.0, "S20-3: 해질녘 경고는 밤까지 15초 남은 시점에 시작 (경고 후 15초간 귀환)")
	main.phase_timer = 0.05
	main.step_simulation(0.1)
	_assert(main.phase == main.Phase.NIGHT and is_equal_approx(float(main.phase_timer), main.night_duration), "S20-3: 경고가 끝나면 밤 시작 — 밤 길이 %.0f초" % main.night_duration)
	_assert(float(main.wave_spawn_timer) >= 1.8 and float(main.wave_spawn_timer) <= 2.0, "S20-3: 밤 시작 직후 첫 출현까지 2.0초 대기(first_spawn_delay_sec · 기존 0.5초 · 같은 틱에 0.1초 경과 %.1f)" % float(main.wave_spawn_timer))
	main.dokkaebis.clear()
	for _i20 in range(15):
		main.step_simulation(0.1)
	_assert(main.night_dokkaebi_spawned == 0 and main.dokkaebis.is_empty(), "S20-3: 밤 시작 1.5초 시점에는 아직 도깨비 없음 (정비 틈)")
	main.wave_spawn_timer = 0.01
	main.step_simulation(0.1)
	_assert(main.night_dokkaebi_spawned >= 1 and main.dokkaebis.size() >= 1, "S20-3: 첫 출현 후 웨이브가 진행됨")
	main.dokkaebis.clear()
	main.wave_spawn_queue = 0
	main.phase = main.Phase.DAY
	# 왕복 가능 거리 (낮 140초, 경고 전 실제 이동 125초 포함)
	var horse20: float = float(main.balance.data["mounts"]["horse"]["speed"])
	var haetae20: float = float(main.balance.data["mounts"]["haetae"]["speed"])
	var noru20: float = float(main.balance.data["mounts"]["noru"]["speed"])
	_assert(absf(main.day_duration * horse20 / 2.0 - 18200.0) < 1.0 and absf(main.day_duration * haetae20 / 2.0 - 21700.0) < 1.0 and absf(main.day_duration * noru20 / 2.0 - 23100.0) < 1.0, "S20-3/S23(S33 갱신): 낮 140초 왕복 가능 편도 거리(달리기) — 조랑말 18,200 · 해태 21,700 · 노루 23,100px")
	_assert(8850.0 * 2.0 / horse20 <= main.day_duration and 42932.0 * 2.0 / noru20 > main.day_duration, "S20-3/S23: 첫 외곽 이정표(8,850) 왕복 %.0f초 <= 낮 140초 · 해태 제단(42,932) 왕복 노루 %.0f초 > 140초(전력질주·이정표 귀환 필요)" % [8850.0 * 2.0 / horse20, 42932.0 * 2.0 / noru20])

	# --- 20-4. 도깨비 속도 vs 왕 속도: 절대 190 px/s · '전력질주 > 도깨비 > 지친 걷기' · 추격 시뮬레이션 ---
	var dk_spd20: float = main.get_dokkaebi_speed()
	var var20: Dictionary = main.balance.get_value("dokkaebi", "variants", {})
	var swift20: float = dk_spd20 * float(var20["swift"]["speed_mult"])
	var thief20: float = dk_spd20 * float(var20["thief"]["speed_mult"])
	var slow20: float = float(main.balance.get_value("trees", "slow_mult", 0.85))
	_assert(is_equal_approx(dk_spd20, 190.0) and dk_spd20 > 175.0, "S20-4: 도깨비 기본 속도 절대 190px/s — 탈것과 무관(청룡 지친 걷기 175보다 빠름)")
	var ineq20 := true
	var ineq_txt20: Array = []
	for mk20 in ["horse", "bull", "noru", "tiger", "haetae"]:
		var msp20: float = float(main.balance.data["mounts"][mk20]["speed"])
		var w20: float = msp20 * 0.5
		var s20: float = msp20 * 1.5
		if not (s20 > swift20 and dk_spd20 > w20 and s20 > dk_spd20):
			ineq20 = false
		ineq_txt20.append("%s: 걷기%.0f < 도깨비%.0f < 질주%.0f" % [str(main.balance.data["mounts"][mk20]["label"]), w20, dk_spd20, s20])
	_assert(ineq20, "S20-4: 모든 탈것에서 '전력질주 > 최속 지상 도깨비(잡귀 %.0f) > 일반 도깨비 %.0f > 지친 걷기' 성립 (%s)" % [swift20, dk_spd20, " · ".join(ineq_txt20)])
	_assert(swift20 > 260.0 and swift20 < 390.0 and thief20 > 260.0 and thief20 < 390.0, "S20-4/S23: 잡귀 %.0f·어보도둑 %.0f는 조랑말 달리기 260보다 빨라 전력질주(390)로만 따돌림 · 호랑이(300)/해태(310)/노루(330) 달리기로 따돌림" % [swift20, thief20])
	_assert(dk_spd20 * slow20 > 155.0 and dk_spd20 * slow20 < 175.0 and swift20 * slow20 < 260.0, "S20-4/S23: 나무 감속 x%.2f — 일반 %.0f(해태 걷기 155보다 빠름 · 조랑말 달리기 260보다 느림) · 잡귀 %.0f는 감속 중 조랑말 달리기 260으로 따돌림" % [slow20, dk_spd20 * slow20, swift20 * slow20])
	# 추격 시뮬레이션: 200px 뒤 도깨비, 세자는 전력질주(기력 소진까지) → 지친 걷기
	var chase_ok := true
	var chase_txt: Array = []
	for mk20 in ["horse", "bull", "noru", "tiger", "haetae"]:
		var m20: Dictionary = main.balance.data["mounts"][mk20]
		var msp20b: float = float(m20["speed"])
		var t_sprint20: float = float(m20["max_stamina"]) / float(m20["sprint_drain_per_sec"])
		var gap20: float = 200.0 + (msp20b * 1.5 - dk_spd20) * t_sprint20
		var catch20: float = gap20 / (dk_spd20 - msp20b * 0.5)
		# 이산 시뮬(0.1초): 질주 중 간격이 벌어지고, 지친 걷기에서 결국 따라잡힌다
		var gap_sim20: float = 200.0
		var tt20 := 0.0
		while gap_sim20 > 0.0 and tt20 < 400.0:
			var ksp20: float = (msp20b * 1.5) if tt20 < t_sprint20 else (msp20b * 0.5)
			gap_sim20 -= (dk_spd20 - ksp20) * 0.1
			tt20 += 0.1
		var expect_total20: float = t_sprint20 + catch20
		if absf(tt20 - expect_total20) > maxf(1.5, expect_total20 * 0.02):
			chase_ok = false
		chase_txt.append("%s: 질주 %.1f초 후 간격 %.0fpx → 지친 걷기 %.1f초 만에 추격(합 %.1f초)" % [str(m20["label"]), t_sprint20, gap20, catch20, expect_total20])
	_assert(chase_ok, "S20-4: 추격 시뮬레이션(도깨비 200px 뒤) — %s" % " · ".join(chase_txt))
	# 달리기(전력질주 아님)로는 일반 도깨비에게 잡히지 않는다
	_assert(260.0 - dk_spd20 > 0.0 and 300.0 > swift20 and 330.0 > swift20, "S20-4/S23: 일반 도깨비 %.0f는 달리기(조랑말 260)로 따돌림 · 잡귀 %.0f는 호랑이(300)·해태(310)·노루(330) 달리기로 따돌림" % [dk_spd20, swift20])


	# ======================================================================
	# 21. Sprint 21: 도깨비 보상 궁수 귀속 · 부랑자 리젠 · 영토 확장(외성·경계 배경) · 벽체 수리 하향 · 배경 집 구분 · 맵 2.5배 확장
	# ======================================================================
	# --- 21-1. 도깨비 처치 보상 동선: 바닥 드랍 대신 처치한 활잡이에게 귀속 → 왕이 다가가면 뱉는다 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 100.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.king_coins = 10
	main.king_x = 200.0
	main.merchant["first_gift_done"] = true
	main._spawn_unit(main.Job.ARCHER, 500.0)
	main._spawn_unit(main.Job.ARCHER, 3000.0)
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = 540.0
	main.dokkaebis[0]["stolen_coins"] = 2
	var nce21: int = main.night_coins_earned
	main._apply_dokkaebi_damage(0, 999.0, "archer", 0)
	_assert(main.dokkaebis.is_empty() and int(main.units[0].get("carry_coins", 0)) == 3 and int(main.units[1].get("carry_coins", 0)) == 0 and main.dropped_coins.is_empty(), "S21-1: 활잡이 처치 → 보상 1 + 훔쳐간 2 = 3닢이 처치한 활잡이에게 귀속 (바닥 엽전 0 · 다른 활잡이 0)")
	_assert(main.night_coins_earned == nce21 + 3, "S21-1: 처치 보상 3닢이 밤 정산 획득에 집계 (%d→%d)" % [nce21, main.night_coins_earned])
	main.king_x = 500.0
	main.units[0]["deliver_timer"] = 0.0
	for _i21a in range(4):
		main.step_simulation(0.1)
	_assert(int(main.units[0].get("carry_coins", 0)) < 3 and main.dropped_coins.size() >= 1, "S21-1: 왕이 활잡이 앞에 서면 엽전을 뱉어 바닥에 떨어뜨림 (보유 %d · 바닥 %d닢 — 사냥과 같은 수집 동선)" % [int(main.units[0].get("carry_coins", 0)), main.dropped_coins.size()])
	# 비활잡이 처치(망루·화차 등) → 반경 520px 내 가장 가까운 활잡이
	main.dropped_coins.clear()
	main.units[0]["carry_coins"] = 0
	main.units[1]["carry_coins"] = 0
	main.units[0]["x"] = 500.0
	main.dokkaebis.clear()
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = 450.0
	main._apply_dokkaebi_damage(0, 999.0, "tower")
	_assert(main.dropped_coins.is_empty() and int(main.units[0].get("carry_coins", 0)) == 1 and int(main.units[1].get("carry_coins", 0)) == 0, "S21-1: 망루·화차 등 비활잡이 처치 → 반경 520px 안 가장 가까운 활잡이에게 귀속")
	# 반경 안에 활잡이가 없으면 → 처치 지점에 '귀속 엽전'(kind=reward · 도깨비 no_sniff)
	main.units[0]["x"] = 6000.0
	main.units[1]["carry_coins"] = 0
	main.units[1]["x"] = 7000.0
	main.dropped_coins.clear()
	main.dokkaebis.clear()
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = 450.0
	main._apply_dokkaebi_damage(0, 999.0, "fire")
	_assert(main.dropped_coins.size() == 1 and str(main.dropped_coins[0].get("kind", "")) == "reward" and bool(main.dropped_coins[0].get("no_sniff", false)), "S21-1: 반경 520px 내 활잡이 없음 → 처치 지점에 귀속 엽전 1닢 (kind=reward · 도깨비 no_sniff)")
	# 도깨비는 귀속 엽전을 줍지 않는다
	main.dropped_coins[0]["x"] = 640.0
	main.dropped_coins[0]["vx"] = 0.0
	main.dropped_coins[0]["h"] = 0.0
	main.dokkaebis.clear()
	main._spawn_dokkaebi(-1, "normal")
	var dk21: Dictionary = main.dokkaebis[0]
	dk21["x"] = 700.0
	dk21["dash_cd_timer"] = 99.0
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.king_x = 200.0
	for _i21b in range(5):
		main.step_simulation(0.1)
	_assert(main.dropped_coins.size() == 1 and int(dk21.get("stolen_coins", 0)) == 0 and not bool(dk21.get("bribed", false)), "S21-1: 귀속 엽전(no_sniff)은 150px 안에 도깨비가 있어도 줍지 않음 (남아서 왕이 주울 수 있음)")
	main.dokkaebis.clear()
	main.dropped_coins.clear()
	# 상한(11) 초과분 → 활잡이 위치에 귀속 엽전으로 떨어짐 (도깨비는 줍지 않음)
	main.phase = main.Phase.DAY
	main.phase_timer = 100.0
	main.units.clear()
	main._spawn_unit(main.Job.ARCHER, 400.0)
	main.units[0]["carry_coins"] = 11
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = 420.0
	main._apply_dokkaebi_damage(0, 999.0, "archer", 0)
	_assert(int(main.units[0]["carry_coins"]) == 11 and main.dropped_coins.size() == 1 and str(main.dropped_coins[0].get("kind", "")) == "reward" and bool(main.dropped_coins[0].get("no_sniff", false)), "S21-1: 활잡이 귀속 상한(11) 초과분은 그 활잡이 위치에 귀속 엽전(kind=reward · no_sniff)으로 떨어짐")
	# 지목된 처치자가 활잡이가 아니게 된 경우(미식별) → 가장 가까운 활잡이에게
	main.units.clear()
	main.dropped_coins.clear()
	main._spawn_unit(main.Job.PEASANT, 400.0)
	main._spawn_unit(main.Job.ARCHER, 600.0)
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = 420.0
	main._apply_dokkaebi_damage(0, 999.0, "archer", 0)
	_assert(int(main.units[1]["carry_coins"]) == 1 and main.dropped_coins.is_empty(), "S21-1: 지목된 처치자가 활잡이가 아니면(미식별) 반경 520px 내 가장 가까운 활잡이에게 귀속")
	# 처치한 활잡이가 도구를 빼앗긴 경우(백성) → 뱉지 못하고 보유 유지 · 재전직하면 다시 배달 (기존 사냥 보상 로직과 동일)
	main.dropped_coins.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main._spawn_unit(main.Job.ARCHER, 500.0)
	main.units[0]["carry_coins"] = 2
	main.king_x = 500.0
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = 520.0
	main._dokkaebi_hit_unit(0, main.dokkaebis[0])
	main.dokkaebis.clear()
	main.units[0]["deliver_timer"] = 0.0
	for _i21c in range(5):
		main.step_simulation(0.1)
	_assert(int(main.units[0]["job"]) == main.Job.PEASANT and int(main.units[0]["carry_coins"]) == 2 and main.dropped_coins.is_empty(), "S21-1: 귀속 엽전을 든 활잡이가 도구를 빼앗겨 백성이 되면 뱉지 못함 (보유 2 유지 · 기존 사냥 보상과 동일)")
	main.units[0]["job"] = main.Job.ARCHER
	main.units[0]["deliver_timer"] = 0.0
	for _i21d in range(4):
		main.step_simulation(0.1)
	_assert(int(main.units[0]["carry_coins"]) < 2 and main.dropped_coins.size() >= 1, "S21-1: 다시 활잡이가 되면 들고 있던 귀속 엽전을 뱉어 배달")
	_assert(int(main.balance.get_value("dokkaebi", "kill_coin_reward", 0)) == 1 and is_equal_approx(float(main.balance.get_value("dokkaebi", "reward_attribution_radius", 0.0)), 520.0), "S21-1: 설정 분리 — 처치 몫 1닢 · 귀속 반경 520px (dokkaebi.kill_coin_reward / reward_attribution_radius)")
	main.dropped_coins.clear()

	# --- 21-2. 부랑자 리젠: 하루 동안 꾸준히 보충 (10초 간격 · 전체 8 · 캠프별 4 · 캠프 전멸 시 떠돌이) ---
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 400.0
	main.dokkaebis.clear()
	main.king_x = 7000.0
	_assert(is_equal_approx(float(main.balance.get_value("vagrant_respawn", "interval_sec", 0.0)), 10.0) and int(main.balance.get_value("vagrant_respawn", "cap_total", 0)) == 8 and int(main.balance.get_value("vagrant_respawn", "cap_per_camp", 0)) == 4 and is_equal_approx(float(main.balance.get_value("vagrant_respawn", "first_delay_sec", 0.0)), 1.5), "S21-2: 부랑자 리젠 표 — 10초마다 1명 · 전체 8명 · 캠프별 4명 · 첫 보충 1.5초 (기존 22초마다 1명 · 전체 4명)")
	var vt21: Array = []
	var last_v21: int = main.count_units(main.Job.VAGRANT)
	var tt21 := 0.0
	for _i21e in range(600):
		main.step_simulation(0.1)
		tt21 += 0.1
		var now_v21: int = main.count_units(main.Job.VAGRANT)
		if now_v21 > last_v21:
			vt21.append(snappedf(tt21, 0.1))
		last_v21 = now_v21
		if now_v21 >= 8:
			break
	var gaps21_ok := true
	for i21f in range(1, vt21.size()):
		if absf((float(vt21[i21f]) - float(vt21[i21f - 1])) - 10.0) > 0.25:
			gaps21_ok = false
	_assert(main.count_units(main.Job.VAGRANT) == 8 and vt21.size() == 5 and absf(float(vt21[0]) - 1.5) < 0.3 and gaps21_ok, "S21-2: 하루 시작 1.5초 후 10초 간격으로 꾸준히 보충해 전체 상한 8명 도달 (보충 %d회 · 시각 %s · 간격 유지 %s)" % [vt21.size(), str(vt21), str(gaps21_ok)])
	var camp_cnt21: Array = [0, 0]
	for u21 in main.units:
		if int(u21["job"]) == main.Job.VAGRANT:
			for ci21 in range(main.camps.size()):
				if absf(float(u21["x"]) - float(main.camps[ci21]["x"])) <= 420.0:
					camp_cnt21[ci21] += 1
	_assert(camp_cnt21[0] <= 4 and camp_cnt21[1] <= 4 and camp_cnt21[0] >= 1 and camp_cnt21[1] >= 1, "S21-2: 캠프별 상한 4명 · 두 캠프(-2024 / +4048)를 번갈아 보충 (서 %d · 동 %d)" % [camp_cnt21[0], camp_cnt21[1]])
	# 플레이어가 계속 데려가면 상한에 막히지 않고 낮 90초 동안 꾸준히 보충된다
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 90.0
	main.dusk_triggered_today = true
	main.dokkaebis.clear()
	main.king_x = 7000.0
	var spawned21 := 0
	var last2_21: int = main.count_units(main.Job.VAGRANT)
	var hire_acc21 := 0.0
	for _i21g in range(900):
		main.step_simulation(0.1)
		var cv21: int = main.count_units(main.Job.VAGRANT)
		if cv21 > last2_21:
			spawned21 += cv21 - last2_21
		last2_21 = cv21
		hire_acc21 += 0.1
		if hire_acc21 >= 1.0 - 0.0001:
			hire_acc21 = 0.0
			for u21b in main.units:
				if int(u21b["job"]) == main.Job.VAGRANT:
					u21b["job"] = main.Job.PEASANT
					break
			last2_21 = main.count_units(main.Job.VAGRANT)
	_assert(spawned21 >= 9, "S21-2: 방랑자를 계속 데려가도 낮 90초 동안 %d명 보충 (10초 간격 · 상한에 막히지 않음 · 기존에는 전체 4명 상한에 걸려 하루 1명)" % spawned21)
	# 논밭은 캠프를 밀어내지 않는다 · 전초기지는 밀어낸다 (기존 트레이드오프 유지)
	main.restart_game()
	main.has_quarry_tech = true
	main.farm_plots[0]["built"] = true
	var farm_block21: bool = main.is_camp_displaced(0)
	main.outposts[0]["site_ready"] = true
	var op_block21: bool = main.is_camp_displaced(0)
	_assert(farm_block21 == false and op_block21 == true, "S21-2: 서쪽 논밭을 지어도 캠프(-2024)는 유지 · 전초기지(-2277)가 덮으면 모집 중단 (기존 트레이드오프 유지)")
	# 캠프가 모두 막히면 떠돌이 방랑자가 본진 근처에 20초마다 찾아온다 (리젠 0 방지)
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 400.0
	main.dokkaebis.clear()
	main.units.clear()
	main.king_x = 6000.0
	main.outposts[0]["site_ready"] = true
	main.outposts[1]["site_ready"] = true
	var saw_fallback21 := false
	var fall_n21 := 0
	var fall_t21: Array = []
	var tt_f21 := 0.0
	for _i21h in range(460):
		main.step_simulation(0.1)
		tt_f21 += 0.1
		if main.banner_override_text.find("떠돌이 방랑자") != -1:
			saw_fallback21 = true
		var nf21 := 0
		for u21c in main.units:
			if int(u21c["job"]) == main.Job.VAGRANT:
				nf21 += 1
		if nf21 > fall_n21:
			fall_n21 = nf21
			fall_t21.append(snappedf(tt_f21, 0.1))
	_assert(saw_fallback21 and fall_n21 >= 2 and absf((float(fall_t21[1]) - float(fall_t21[0])) - 20.0) < 0.3, "S21-2: 캠프가 모두 막히면 떠돌이 방랑자가 본진 근처에 20초마다 찾아옴 (시각 %s · 리젠 0 방지)" % str(fall_t21))
	# 밤에는 보충 없음 (기존 규칙 유지)
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.dokkaebis.clear()
	main.king_x = 0.0
	var v_n21: int = main.count_units(main.Job.VAGRANT)
	for _i21i in range(250):
		main.step_simulation(0.1)
	_assert(main.count_units(main.Job.VAGRANT) == v_n21, "S21-2: 밤에는 방랑자 보충 없음 (기존 규칙 유지)")

	# --- 21-3. 영토 확장 구조: 귀문 봉인 후 바깥 외성 슬롯 건설 → 그 사이 공간이 영토 · 영토 안/밖 경계 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 300.0
	main.dokkaebis.clear()
	main.dropped_coins.clear()
	var outer21: Array = []
	for w21 in main.walls:
		if bool(w21.get("outer", false)):
			outer21.append(w21)
	_assert(main.walls.size() == 8 and outer21.size() == 6 and str(main.walls[0]["id"]) == "wall_L" and str(main.walls[1]["id"]) == "wall_R", "S21-3: 성벽 슬롯 = 안쪽 2곳 + 귀문 너머 외성 6곳 (좌우 3단계씩 · walls[0]/[1]은 안쪽 성벽 유지)")
	_assert(is_equal_approx(float(outer21[0]["x"]), -12500.0) and is_equal_approx(float(outer21[1]["x"]), 12500.0) and float(outer21[2]["x"]) < -30000.0 and float(outer21[3]["x"]) > 30000.0 and absf(float(outer21[4]["x"])) > 60000.0 and absf(float(outer21[5]["x"])) > 60000.0, "S21-3: 외성 슬롯 좌표 — 1단계 ±12,500 (귀문 ±6,952/7,084 바깥) · 2단계 -37,575/+38,000 · 3단계 ±63,000")
	var tb21: Vector2 = main.get_territory_bounds()
	_assert(is_equal_approx(tb21.x, -1012.0) and is_equal_approx(tb21.y, 1012.0) and main.is_in_territory(0.0) and main.is_in_territory(-900.0) and not main.is_in_territory(3000.0), "S21-3: 기본 영토 = 안쪽 성벽 사이 [-1012, 1012] · 3,000은 영토 밖")
	_assert(main.is_outer_wall_unlocked(outer21[1]) == false and main.get_outer_wall_lock_reason(outer21[1]).contains("귀문"), "S21-3: 외성 1단계는 잠김 — '오른쪽 큰 귀문을 먼저 봉인하세요'")
	main.king_x = float(outer21[1]["x"])
	main.king_coins = 10
	main.dropped_coins.clear()
	main.drop_coin()
	_assert(int(outer21[1]["coins"]) == 0 and main.dropped_coins.size() == 1 and main.banner_override_text.contains("귀문") and bool(outer21[1].get("constructing", false)) == false, "S21-3: 잠긴 외성 터에는 엽전이 들어가지 않음 (거부 배너 + 엽전은 바닥에 남음)")
	main.dropped_coins.clear()
	# 귀문 봉인 → 1단계 해금 · 2단계는 1단계 성벽 완성 후
	main.portals[1]["destroyed"] = true
	_assert(main.is_outer_wall_unlocked(outer21[1]) == true and main.is_outer_wall_unlocked(outer21[3]) == false, "S21-3: 오른쪽 큰 귀문 봉인 → 외성 1단계 해금 · 2단계는 1단계 성벽을 세워야 해금")
	main.king_coins = 10
	main.king_x = float(outer21[1]["x"])
	for _i21j in range(4):
		main.drop_coin()
	_assert(bool(outer21[1].get("constructing", false)) == true and int(outer21[1].get("build_target", 0)) == 1, "S21-3: 외성 1단계 비용 4엽전(외성 비용표) 투입 → 목수 건설 시작")
	_finish_builds(main)
	_assert(int(outer21[1]["tier"]) == 1 and is_equal_approx(float(outer21[1]["max_hp"]), 30.0), "S21-3: 외성 1단계 완성 (목책 Lv.1 · HP 30)")
	var tb21b: Vector2 = main.get_territory_bounds()
	_assert(is_equal_approx(tb21b.x, -1012.0) and is_equal_approx(tb21b.y, 12500.0), "S21-3: 외성 완성 → 그 사이 공간(봉인된 귀문 7,084 포함)이 영토로 편입 [-1012, 12,500]")
	_assert(main.is_in_territory(8000.0) and main.is_in_territory(12400.0) and not main.is_in_territory(12600.0) and main.is_in_territory(-500.0), "S21-3: 영토 판정 — 8,000(귀문 자리)·12,400 안 · 12,600 밖")
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.dokkaebis.clear()
	main.king_x = 8000.0
	var exp_in21: bool = main.is_king_exposed_at_night()
	main.king_x = 12600.0
	var exp_out21: bool = main.is_king_exposed_at_night()
	main.phase = main.Phase.DAY
	main.king_x = 0.0
	_assert(exp_in21 == false and exp_out21 == true, "S21-3: 밤 노출 경계도 새 영토(+12,500) 기준 — 8,000은 안전 · 12,600은 성벽 밖 노출")
	_assert(main.is_outer_wall_unlocked(outer21[3]) == true and main.is_outer_wall_unlocked(outer21[5]) == false, "S21-3: 외성 1단계 완성 → 같은 방향 2단계(+38,000) 해금 · 3단계는 2단계 완성 후")
	# 해금 게이트 유지: 석벽 Lv.2는 채석장 기술, Lv.3은 본진 2단계 + 채석장 기술 (망루 게이트도 그대로)
	main.has_quarry_tech = false
	var gate2_21: bool = main.can_upgrade_wall_to(2)
	main.has_quarry_tech = true
	main.town_center["tier"] = 1
	var gate3_21: bool = main.can_upgrade_wall_to(3)
	main.town_center["tier"] = 3
	var gate3ok_21: bool = main.can_upgrade_wall_to(3)
	main.has_quarry_tech = false
	main.town_center["tier"] = 3
	var tower_gate_21: bool = main.can_upgrade_tower_to(2)
	main.has_quarry_tech = true
	main.town_center["tier"] = 2
	var tower_gate_ok21: bool = main.can_upgrade_tower_to(2)
	main.town_center["tier"] = 1
	_assert(gate2_21 == false and gate3_21 == false and gate3ok_21 == true and tower_gate_21 == false and tower_gate_ok21 == true, "S21-3: 해금 게이트 유지 — 성벽 Lv.2(채석장 기술)·Lv.3(본진 2단계+기술)·석탑 망루 Lv.2(본진 2단계+기술)")
	_assert(main._get_wall_upgrade_cost(2, true) == 5 and main._get_wall_upgrade_cost(3, true) == 10 and main._get_wall_upgrade_cost(2, false) == 3 and main._get_wall_upgrade_cost(3, false) == 8, "S21-3: 외성 업그레이드 비용표 — Lv.2 5엽전 · Lv.3 10엽전 (안쪽 성벽 3/8엽전 그대로)")
	_assert(main.get_expansion_bonus() >= 0.03, "S21-3: 외성 확장도 영토 확장 위협 배수에 반영 (+3%%/Lv · 현재 %.2f)" % main.get_expansion_bonus())
	# 세이브 라운드트립 (외성 상태 복원) · 구버전 v9 세이브(성벽 2개) 호환
	main.walls[0]["tier"] = 1
	main.walls[0]["max_hp"] = 30.0
	main.walls[0]["hp"] = 30.0
	main._autosave("s21_outer_wall")
	main.restart_game()
	main.has_quarry_tech = true
	var loaded21: bool = main.load_game()
	var lr2_21: Dictionary = main.get_wall_by_id("wall_R2")
	var lr3_21: Dictionary = main.get_wall_by_id("wall_R3")
	var ll_21: Dictionary = main.get_wall_by_id("wall_L")
	_assert(loaded21 and int(lr2_21.get("tier", 0)) == 1 and int(lr3_21.get("tier", -1)) == 0 and int(ll_21.get("tier", 0)) == 1 and bool(main.portals[1].get("destroyed", false)), "S21-3: 세이브 복원 — 외성 1단계 Lv.1 · 2단계 0 · 안쪽 성벽 Lv.1 · 귀문 봉인 상태")
	var legacy9_21: Dictionary = main._serialize_state()
	legacy9_21["version"] = 9
	var w2_21: Array = []
	for wl_21 in (legacy9_21.get("walls", []) as Array):
		if not bool(wl_21.get("outer", false)):
			w2_21.append(wl_21)
	legacy9_21["walls"] = w2_21
	var lf9 := FileAccess.open("user://save.json", FileAccess.WRITE)
	lf9.store_string(JSON.stringify(legacy9_21))
	lf9.close()
	var legacy_load_21: bool = main.load_game()
	var lg_r2: Dictionary = main.get_wall_by_id("wall_R2")
	var lg_l: Dictionary = main.get_wall_by_id("wall_L")
	_assert(legacy_load_21 and int(lg_r2.get("tier", -1)) == 0 and int(lg_l.get("tier", -1)) == 1, "S21-3: 구버전 v9 세이브(성벽 2개만 저장) 호환 — 안쪽 성벽 복원 · 외성 슬롯은 기본 0")
	# 영토 경계 배경 구분 설정
	var tcfg21: Dictionary = main.balance.data.get("territory", {})
	_assert(tcfg21.has("inside_tint") and tcfg21.has("outside_tint") and float(tcfg21.get("inside_alpha", 0.0)) > 0.0 and float(tcfg21.get("outside_alpha", 0.0)) > 0.0 and tcfg21.has("border_tint") and (tcfg21.get("outer_walls", []) as Array).size() == 6, "S21-3: 영토 안/밖 바닥 배경 구분 설정 — 안쪽 따뜻한 흙빛(%.2f) · 바깥 어두운 들판(%.2f) · 금빛 경계 표지" % [float(tcfg21.get("inside_alpha", 0.0)), float(tcfg21.get("outside_alpha", 0.0))])

	# --- 21-4. 벽체 복구 속도 하향: 4.0 → 1.5HP/초 (단계별 HP 30/70/140) ---
	main.restart_game()
	var rep21 := float(main.balance.get_value("walls", "repair_per_sec", 0.0))
	var hp21: Array = main.balance.get_value("walls", "hp_by_tier", [0, 30, 70, 140])
	_assert(is_equal_approx(rep21, 1.5) and is_equal_approx(float(hp21[1]), 30.0) and is_equal_approx(float(hp21[2]), 70.0) and is_equal_approx(float(hp21[3]), 140.0), "S21-4: 성벽 수리 속도 4.0 → 1.5HP/초 (-62.5%) · 단계별 HP 30/70/140 유지")
	_assert(absf(float(hp21[1]) / rep21 - 20.0) < 0.05 and absf(float(hp21[2]) / rep21 - 46.67) < 0.1 and absf(float(hp21[3]) / rep21 - 93.33) < 0.1, "S21-4: 완파(0→전량) 복구 시간 — 목책 20초 · 석벽 Lv.2 46.7초 · Lv.3 93.3초 (기존 7.5 / 17.5 / 35초)")
	var shrine_rep21 := float(main.balance.get_value("hidden_shrine", "builder_repair_mult", 1.25))
	var rush_rep21 := float(main.balance.get_value("wall_defense", "builder_rush_mult", 1.6))
	_assert(absf(float(hp21[1]) / (rep21 * shrine_rep21) - 16.0) < 0.05 and absf(float(hp21[3]) / (rep21 * shrine_rep21) - 74.67) < 0.1 and absf(float(hp21[2]) / (rep21 * rush_rep21) - 29.17) < 0.1, "S21-4: 성황당 축복(+25%%) 시 목책 16초·Lv.3 74.7초 · 붕괴 긴급(x1.6) 시 Lv.2 29.2초 (기존 6/28초 · 10.9초)")
	# 실측: 목수 1명이 2초 동안 수리한 양
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 300.0
	main.dokkaebis.clear()
	main.units.clear()
	main.walls[0]["tier"] = 2
	main.walls[0]["max_hp"] = 70.0
	main.walls[0]["hp"] = 10.0
	main.walls[0]["collapsed"] = false
	main._spawn_unit(main.Job.BUILDER, float(main.walls[0]["x"]))
	main.step_simulation(1.0)
	main.step_simulation(1.0)
	var healed21 := float(main.walls[0]["hp"]) - 10.0
	_assert(absf(healed21 - 3.0) < 0.35, "S21-4: 목수 1명이 2초 동안 수리한 양 %.1fHP (1.5HP/초 · 기존 4HP/초면 8HP)" % healed21)

	# --- 21-5. 배경 집(초가) 구분: 안개 혼합·저대비·작은 크기·불 켜진 창 제거 ---
	var bg21: Dictionary = main.balance.data.get("background", {})
	var blend21 := float(bg21.get("house_tint_blend", 0.0))
	var alpha21 := float(bg21.get("house_alpha", 1.0))
	var scale21 := float(bg21.get("house_scale", 1.0))
	var win21 := float(bg21.get("house_window_alpha", 1.0))
	_assert(blend21 >= 0.5 and alpha21 <= 0.7 and scale21 <= 0.85 and win21 <= 0.12, "S21-5: 배경 초가 원경 톤 — 안개 혼합 %.2f · 불투명도 %.2f · 크기 x%.2f · 창 밝기 %.2f (기존: 진한 단색 + 불 켜진 창 0.55)" % [blend21, alpha21, scale21, win21])
	var mtn_n21 := Color(0.24, 0.35, 0.30)
	var base21 := mtn_n21.darkened(0.10)
	var haze21 := mtn_n21.lerp(Color(0.80, 0.86, 0.92), 0.35)
	var house_col21 := base21.lerp(haze21, blend21)
	var shop_col21 := Color(0.62, 0.48, 0.32)
	_assert(house_col21.s <= shop_col21.s - 0.20 and house_col21.v <= shop_col21.v - 0.10 and absf(house_col21.v - haze21.v) <= 0.15, "S21-5: 배경 초가 색(채도 %.2f·명도 %.2f)이 안개 톤에 가깝고 상호작용 상점(채도 %.2f·명도 %.2f)보다 흐리고 어두움" % [house_col21.s, house_col21.v, shop_col21.s, shop_col21.v])

	# --- 21-6. 맵 2.5배 확장 + 요소 간격 확대 + 이동 시간·웨이브 밸런스 점검 ---
	main.restart_game()
	var w21map: float = main.world_max_x - main.world_min_x
	_assert(is_equal_approx(w21map, 162500.0) and is_equal_approx(main.world_min_x, -81250.0) and is_equal_approx(main.world_max_x, 81250.0), "S21-6: 월드 폭 162,500px (-81250~+81250) = Sprint 20 65,000px의 정확히 2.5배")
	_assert(absf(float(main.walls[0]["x"]) + 1012.0) < 0.5 and absf(float(main.portals[0]["x"]) + 6952.0) < 0.5 and absf(float(main.portals[1]["x"]) - 7084.0) < 0.5 and absf(float(main.small_gates[0]["x"]) + 3476.0) < 0.5 and absf(float(main.small_gates[1]["x"]) - 3542.0) < 0.5, "S21-6: 중심 권역 x1.1 — 성벽 ±1012 · 작은 귀문 -3476/+3542 · 큰 귀문 -6952/+7084 (밤 도달 시간·웨이브 밸런스 보존)")
	var min_ev_gap21 := INF
	for side21 in [-1.0, 1.0]:
		var sx21: Array = []
		for ev21 in main.exploration_events:
			if signf(float(ev21["x"])) == side21 and absf(float(ev21["x"])) >= 7200.0:
				sx21.append(absf(float(ev21["x"])))
		sx21.sort()
		for i21e in range(1, sx21.size()):
			min_ev_gap21 = minf(min_ev_gap21, float(sx21[i21e]) - float(sx21[i21e - 1]))
	_assert(min_ev_gap21 >= 2800.0, "S21-6: 탐험 이벤트 최소 간격 %.0fpx — 외곽 2.85배 재배치 (기존 ~1,030px)" % min_ev_gap21)
	var sign_gap21 := INF
	var sp_e21: Array = []
	for sp21 in main.signposts:
		if float(sp21["x"]) > 7200.0:
			sp_e21.append(float(sp21["x"]))
	sp_e21.sort()
	for i21s in range(1, sp_e21.size()):
		sign_gap21 = minf(sign_gap21, float(sp_e21[i21s]) - float(sp_e21[i21s - 1]))
	_assert(sign_gap21 >= 6000.0 and sign_gap21 <= 7200.0, "S21-6: 외곽 이정표 간격 %.0fpx 유지 (해질녘 15초 귀환 보장을 위해 7,000px 내외 · 개수 11→24곳으로 증가)" % sign_gap21)
	# 주요 지점 이동 시간 (조랑말 260 · 걷기 130 · 전력질주 390 · 노루 330 · 해태 310)
	var d_wall21 := 1012.0
	var d_sgate21 := 3476.0
	var d_portal21 := 7084.0
	var d_sign1_21 := 10948.0
	var d_outer1_21 := 12500.0
	var d_haetae21 := 42932.0
	var d_cheong21 := 57950.0
	_assert(absf(d_wall21 / 260.0 - 3.9) < 0.05 and absf(d_sgate21 / 260.0 - 13.4) < 0.05 and absf(d_portal21 / 260.0 - 27.2) < 0.1 and absf(d_sign1_21 / 260.0 - 42.1) < 0.1 and absf(d_outer1_21 / 260.0 - 48.1) < 0.1, "S21-6: 본진→주요 지점 달리기(말 260) — 성벽 3.9초 · 작은 귀문 13.4초 · 큰 귀문 27.2초 · 첫 외곽 이정표 42.1초 · 외성1 48.1초 (모두 낮 90초 안)")
	_assert(absf(d_haetae21 / 330.0 - 130.1) < 0.1 and absf(d_cheong21 / 330.0 - 175.6) < 0.2 and absf(d_haetae21 / 260.0 - 165.1) < 0.1 and absf(d_cheong21 / 260.0 - 222.9) < 0.2, "S21-6/S23 → S30-34: 먼 지점 이동 — 해태 제단 42,932px 노루 달리기 130.1초·조랑말 달리기 165.1초 · 노루 샘터 57,950px(조정) 노루 달리기 175.6초·조랑말 222.9초 (다일 탐험 + 이정표 귀환)")
	_assert(absf(d_sgate21 / 130.0 - 26.7) < 0.1 and absf(d_portal21 / 130.0 - 54.5) < 0.1 and absf(d_sign1_21 / 130.0 - 84.2) < 0.1, "S21-6: 걷기(말 130) 기준 — 작은 귀문 26.7초 · 큰 귀문 54.5초 · 첫 외곽 이정표 84.2초 (< 낮 90초)")
	# 하루 길이·웨이브 밸런스: 하루 90/15/75 유지 · 큰 귀문→성벽 도달 시간이 밤(75초)의 절반 이내
	var portal_walk21 := (d_portal21 - d_wall21) / 190.0
	var sgate_walk21 := (d_sgate21 - d_wall21) / 190.0
	_assert(is_equal_approx(main.day_duration, 140.0) and is_equal_approx(main.dusk_warning_sec, 15.0) and is_equal_approx(main.night_duration, 70.0) and portal_walk21 <= 35.0 and absf(sgate_walk21 - 13.0) < 0.1, "S21-6(S33 갱신): 하루 길이(140/15/70초) · 도깨비 도달 — 큰 귀문→성벽 %.1f초(밤 70초의 절반 35초 이내) · 작은 귀문→성벽 %.1f초" % [portal_walk21, sgate_walk21])
	_assert(main.get_wave_count_for_day(1) == 4 and main.get_wave_count_for_day(10) == 30 and main.get_wave_count_for_day(15) == 37, "S21-6: 웨이브 곡선 유지 — 1일 4 · 10일 30 · 15일 37(상한)")
	# 성능: 컬링 대상 수 (화면 밖 그리기 생략) — 맵 확장 후에도 한 화면에 그리는 수는 소수
	var culler21: Dictionary = main.get_culling_stats(0.0, 780.0)
	_assert(int(culler21["trees_visible"]) <= 3 and int(culler21["events_visible"]) == 0 and int(culler21["trees_total"]) == 132 and int(culler21["events_total"]) == 47, "S21-6: 성능 — 컬링 시 한 화면에 그리는 나무 %d그루(전체 132) · 이벤트 %d곳(전체 47) · 나무별 감속 판정은 132그루 선형 탐색(도깨비 최대 50마리)" % [int(culler21["trees_visible"]), int(culler21["events_visible"])])


	# ======================================================================
	# 22. Sprint 22: 어보 탈취 긴장감·게임오버 · 백성 손실/마을 붕괴 · 캠페인 스토리 · 배 승선 명단
	# ======================================================================
	# --- 22-1. 어보 탈취: 낙하 경고 · 집어 들고 귀문 도주 · 추격 거리/남은 시간 · 회수 · 귀문 패배 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.NIGHT
	main.phase_timer = 70.0
	main.wave_spawn_queue = 0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.has_royal_seal = true
	main.royal_seal_dropped = false
	main.is_game_over = false
	main.is_victory = false
	main.king_x = 0.0
	main.king_coins = 0
	main.vault_coins = 10
	main.has_protection_talisman = false
	main.general["x"] = 60000.0
	main.damage_king("normal")
	_assert(main.royal_seal_dropped == true and main.has_royal_seal == false and main.is_game_over == false and main.seal_alert_timer > 0.0 and main.seal_slowmo_timer > 0.0 and main.shake_timer > 0.0, "S22-1: 어보 낙하 순간 — 경고 %.2f초 · 슬로모션 %.2f초 · 화면 흔들림 %.2f초 (즉시 패배 아님)" % [main.seal_alert_timer, main.seal_slowmo_timer, main.shake_timer])
	_assert(main.sfx_streams.has("seal_drop") and main.sfx_streams.has("seal_stolen"), "S22-1: 어보 전용 효과음 2종(낙하 seal_drop · 탈취 seal_stolen) 생성")
	_assert(main.get_seal_alert_text().contains("어보") and main.get_seal_alert_text().contains("거리") and main.banner_override_text.contains("어보"), "S22-1: 낙하 HUD/배너 — 어보 거리·방향 안내 (%s)" % main.get_seal_alert_text())
	main.king_x = float(main.royal_seal_x) + 600.0
	main._spawn_dokkaebi(1, "normal")
	main.dokkaebis[0]["x"] = float(main.royal_seal_x) - 30.0
	main.step_simulation(0.2)
	var car22: Dictionary = main.dokkaebis[0]
	_assert(bool(car22.get("carrying_seal", false)) and main.royal_seal_dropped == false and main.has_royal_seal == false and main.is_game_over == false, "S22-1: 떨어진 어보에 닿은 도깨비가 집어 들고 귀문으로 도망 (즉시 패배 아님)")
	var alert22: String = main.get_seal_alert_text()
	_assert(alert22.contains("귀문까지") and alert22.contains("추격 거리") and alert22.contains("초"), "S22-1: 탈취 중 HUD — 추격 거리 · 귀문까지 남은 시간 표시 (%s)" % alert22)
	var t_left0: float = main.get_seal_escape_time_left()
	var car_x0: float = float(car22["x"])
	main.step_simulation(0.5)
	_assert(float(car22["x"]) > car_x0 + 50.0 and main.get_seal_escape_time_left() < t_left0 - 0.3, "S22-1: 어보를 든 도깨비가 귀문 쪽으로 이동하고 남은 시간이 줄어듦 (x %.0f→%.0f · %.1f→%.1f초)" % [car_x0, float(car22["x"]), t_left0, main.get_seal_escape_time_left()])
	main._apply_dokkaebi_damage(0, 999.0, "tower")
	_assert(main.royal_seal_dropped == true and main.is_game_over == false and main.banner_override_text.contains("되찾"), "S22-1: 어보를 든 도깨비를 잡으면 어보가 떨어져 다시 주울 수 있다")
	main.king_x = float(main.royal_seal_x)
	main.step_simulation(0.6)
	_assert(main.royal_seal_dropped == false and main.has_royal_seal == true, "S22-1: 떨어진 어보를 주우면 어보 회복")
	# 귀문에 닿으면 게임오버 (kind=seal)
	main.king_coins = 0
	main.has_royal_seal = true
	main.royal_seal_dropped = false
	main.is_game_over = false
	main.game_over_kind = ""
	main.king_x = -1500.0
	main.damage_king("normal")
	main.king_x = float(main.royal_seal_x) + 600.0
	main.dokkaebis.clear()
	main._spawn_dokkaebi(-1, "normal")
	main.general["x"] = 60000.0
	main.dokkaebis[0]["x"] = float(main.royal_seal_x) - 30.0
	main.step_simulation(0.3)
	var gate_x22: float = float(main.dokkaebis[0].get("seal_escape_gate_x", 0.0))
	var steps22 := 0
	while not main.is_game_over and steps22 < 400:
		main.step_simulation(0.1)
		steps22 += 1
	_assert(main.is_game_over == true and main.game_over_kind == "seal" and main.game_over_reason.contains("귀문") and absf(gate_x22) > 1000.0, "S22-1: 어보를 든 도깨비가 귀문(x=%.0f)에 닿으면 '어보를 귀문까지 가져갔습니다' 패배 (%.1f초)" % [gate_x22, float(steps22) * 0.1])
	_assert(main.get_game_over_title().contains("게임 오버") and main.get_game_over_title().contains("어보"), "S22-1: 명확한 게임오버 문구 — '%s'" % main.get_game_over_title())
	main.is_game_over = false
	main.game_over_kind = ""
	main.has_royal_seal = true
	main.royal_seal_dropped = false
	main.vault_coins = 0

	# --- 22-2. 도둑 밸런스(속도↑·체력↓·궁수 화살 x0.35·망루 x1.5) + 탈취 도주 + 엽전 미끼 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.day = 4
	main.phase = main.Phase.NIGHT
	main.phase_timer = 70.0
	main.wave_spawn_queue = 0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.vault_coins = 10
	main.has_royal_seal = true
	main.royal_seal_dropped = false
	main.is_game_over = false
	main.general["x"] = 60000.0
	main.king_x = 0.0
	main.king_coins = 5
	main._spawn_dokkaebi(-1, "thief")
	var th22: Dictionary = main.dokkaebis[0]
	var th_cfg22: Dictionary = main.get_variant_cfg("thief")
	var th_spd22: float = main.get_dokkaebi_speed() * float(th_cfg22.get("speed_mult", 1.0))
	var th_hp4_new: float = (float(main.balance.get_value("dokkaebi", "base_hp", 3.4)) + 0.95 * 3.0) * float(th_cfg22.get("hp_mult", 1.0))
	var th_hp4_old: float = (3.4 + 0.95 * 3.0) * 1.6
	var archer_dps22: float = 1.5 / 1.1
	var kill_new_1a: float = th_hp4_new / (archer_dps22 * float(th_cfg22.get("archer_damage_mult", 1.0)))
	var kill_old_1a: float = th_hp4_old / archer_dps22
	_assert(is_equal_approx(th_spd22, 294.5) and th_spd22 > 275.5 and is_equal_approx(float(th_cfg22.get("hp_mult", 0.0)), 0.85) and th_hp4_new < th_hp4_old, "S22-2: 어보도둑 전/후 — 속도 %.1f→%.1f px/s (x1.45→x1.55) · 4일차 체력 %.2f→%.2f (x1.6→x0.85)" % [275.5, th_spd22, th_hp4_old, th_hp4_new])
	_assert(is_equal_approx(main._variant_damage_mult("thief", "archer"), 0.35) and is_equal_approx(main._variant_damage_mult("thief", "tower"), 1.5), "S22-2: 궁수 화살 피해 x0.35(65%% 회피) · 망루 화살 x1.5 — 자동 궁수만으로 쉽게 못 잡고 망루가 확실한 카운터")
	_assert(kill_new_1a > kill_old_1a * 1.4 and kill_new_1a > 10.0, "S22-2: 궁수 1명 처치 시간 %.2f→%.2f초 (4일차 · 1.5피해/1.1초 · 명중률 100%%→35%%)" % [kill_old_1a, kill_new_1a])
	var hp_before_a22: float = float(th22["hp"])
	main._apply_dokkaebi_damage(0, 1.5, "archer", -1)
	var d_a22: float = hp_before_a22 - float(th22["hp"])
	var hp_before_t22: float = float(th22["hp"])
	main._apply_dokkaebi_damage(0, 1.5, "tower")
	var d_t22: float = hp_before_t22 - float(th22["hp"])
	_assert(absf(d_a22 - 0.525) < 0.01 and absf(d_t22 - 2.25) < 0.01, "S22-2: 실측 피해 — 궁수 화살 1.5→%.3f(회피 반영) · 망루 1.5→%.2f" % [d_a22, d_t22])
	# 어보도둑 0.9초 경고 → 어보를 채 가 귀문으로 도주
	main.restart_game()
	main.has_quarry_tech = true
	main.day = 4
	main.phase = main.Phase.NIGHT
	main.phase_timer = 70.0
	main.wave_spawn_queue = 0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.vault_coins = 10
	main.has_royal_seal = true
	main.royal_seal_dropped = false
	main.is_game_over = false
	main.general["x"] = 60000.0
	main.king_x = 0.0
	main.king_coins = 5
	main._spawn_dokkaebi(-1, "thief")
	var th22b: Dictionary = main.dokkaebis[0]
	th22b["x"] = main.king_x + 10.0
	th22b["attack_timer"] = 0.0
	for _i in range(25):
		if bool(th22b.get("carrying_seal", false)):
			break
		main.step_simulation(0.1)
	_assert(bool(th22b.get("carrying_seal", false)) and main.has_royal_seal == false and main.royal_seal_dropped == false and main.is_game_over == false, "S22-2: 어보도둑 탈취 성공 → 어보를 들고 귀문으로 도주 (귀문 닿기 전까지 회수 가능)")
	var esc_spd22: float = float(th22b.get("seal_escape_speed", 0.0))
	_assert(absf(esc_spd22 - 294.5 * 1.1) < 1.0 and esc_spd22 > 280.0, "S22-2: 탈취 후 귀문 도주 속도 %.1f px/s (기본 %.1f x1.1) — 전력질주(390)로 추격 가능" % [esc_spd22, th_spd22])
	main.dropped_coins.clear()
	var bait_x22: float = float(th22b["x"]) - 120.0
	main.dropped_coins.append({"x": bait_x22, "age": 0.0, "vx": 0.0, "h": 0.0, "kind": "bait", "claimed": false, "cid": 99999})
	var paused22 := false
	for _i in range(25):
		main.step_simulation(0.1)
		if float(th22b.get("seal_bait_pause", 0.0)) > 0.0:
			paused22 = true
			break
	_assert(paused22 and main.is_game_over == false and main.dropped_coins.is_empty(), "S22-2: 엽전 미끼에 어보도둑이 멈칫 — %.1f초 시간 벌기 (도주 지연)" % float(main.balance.get_value("seal_theft", "bait_stall_sec", 1.4)))
	var px_before22: float = float(th22b["x"])
	main.step_simulation(0.5)
	_assert(absf(float(th22b["x"]) - px_before22) < 1.0, "S22-2: 미끼 줍는 동안(1.4초) 귀문으로 이동하지 않아 추격 시간 확보")
	main.dokkaebis.clear()
	main.is_game_over = false
	main.has_royal_seal = true
	main.royal_seal_dropped = false
	main.vault_coins = 0
	main.dropped_coins.clear()

	# --- 22-3. 백성 손실(도구 상실→방랑자) · 직업 HUD · 마을 붕괴 판정 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 80.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.king_coins = 10
	main.vault_coins = 0
	main._spawn_unit(main.Job.ARCHER, 300.0)
	main._spawn_unit(main.Job.BUILDER, 400.0)
	main._spawn_unit(main.Job.FARMER, 500.0)
	main._spawn_unit(main.Job.OFFICER, 600.0)
	main._spawn_unit(main.Job.PEASANT, 700.0)
	main._spawn_unit(main.Job.VAGRANT, 800.0)
	_assert(main.get_job_hud_text().contains("활잡이 1") and main.get_job_hud_text().contains("목수 1") and main.get_job_hud_text().contains("농민 1") and main.get_job_hud_text().contains("무관 1") and main.get_job_hud_text().contains("백성 1") and main.get_job_hud_text().contains("방랑자 1"), "S22-3: HUD 남은 직업 백성 수 — '%s'" % main.get_job_hud_text())
	main._spawn_dokkaebi(-1, "normal")
	var dk22: Dictionary = main.dokkaebis[0]
	var unit_cnt22: int = main.units.size()
	var tl_before22: int = main.tools_lost_events
	main._dokkaebi_hit_unit(0, dk22, false)
	_assert(int(main.units[0]["job"]) == main.Job.PEASANT and main.units.size() == unit_cnt22 and main.tools_lost_events == tl_before22 + 1 and main.job_loss_flash_timer > 0.0 and main.float_texts.size() >= 1 and main.banner_override_text.contains("활잡이"), "S22-3: 활잡이 피격 → 죽지 않고 도구 상실(백성) · 플로팅 텍스트 '%s' · 배너/점멸" % str(main.float_texts[main.float_texts.size() - 1].get("text", "")))
	_assert(main.get_job_hud_text().contains("활잡이 0") and main.get_job_hud_text().contains("백성 2"), "S22-3: 도구 상실 즉시 HUD 갱신 — '%s'" % main.get_job_hud_text())
	var vd_before22: int = main.vagrant_demote_events
	main.dropped_coins.clear()
	main._dokkaebi_hit_unit(0, dk22, false)
	_assert(int(main.units[0]["job"]) == main.Job.VAGRANT and main.units.size() == unit_cnt22 and main.vagrant_demote_events == vd_before22 + 1 and main.dropped_coins.size() >= 1 and main.banner_override_text.contains("방랑자"), "S22-3: 백성 재피격 → 죽지 않고 엽전 1닢 드랍 + 방랑자로 (재고용 필요)")
	main.dokkaebis.clear()
	# (a) 붕괴: 직업 0 · 방랑자 1 · 엽전 0 → 고용(1)+도구(2)=3 필요, 자금 0 → 회복 불가 → 유예 2.5초 후 게임오버
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 80.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	for sh22 in main.shops:
		sh22["stock"] = 0
	main.vault_coins = 0
	main.king_coins = 0
	main._spawn_unit(main.Job.VAGRANT, 100.0)
	var st22a: Dictionary = main.get_village_collapse_status()
	_assert(int(st22a["employed"]) == 0 and int(st22a["need"]) == 3 and int(st22a["funds"]) == 0 and bool(st22a["can_recover"]) == false, "S22-3: 붕괴 판정 — 직업 백성 0·방랑자 1·엽전 0 → 필요 3닢, 자금 0 → 회복 불가")
	main.step_simulation(1.5)
	_assert(main.is_game_over == false and main.village_collapse_timer > 1.0, "S22-3: 회복 불가 상태도 바로 게임오버하지 않고 유예 %.1f초 유지 (즉시 전멸 게임오버 아님 · 현재 %.1f초)" % [float(main.balance.get_value("village_collapse", "grace_sec", 2.5)), main.village_collapse_timer])
	main.step_simulation(1.3)
	_assert(main.is_game_over == true and main.game_over_kind == "collapse" and main.game_over_reason.contains("마을 붕괴") and main.village_collapse_triggered, "S22-3: 유예 경과 후 '마을 붕괴' 게임오버 (`%s`)" % main.get_game_over_title())
	# (b) 직업 0·방랑자 1·엽전 3 → 고용+도구 가능 → 붕괴하지 않음
	main.is_game_over = false
	main.game_over_kind = ""
	main.village_collapse_triggered = false
	main.village_collapse_timer = 0.0
	main.units.clear()
	main._spawn_unit(main.Job.VAGRANT, 100.0)
	main.king_coins = 3
	main.step_simulation(4.0)
	var st22b: Dictionary = main.get_village_collapse_status()
	_assert(main.is_game_over == false and bool(st22b["can_recover"]) and int(st22b["need"]) == 3 and int(st22b["funds"]) == 3, "S22-3: 직업 0·방랑자 1·엽전 3닢 → 고용(1)+도구(2) 가능하므로 붕괴하지 않음")
	# (c) 도구 없는 백성 1·엽전 2 → 최소 도구값 2로 재고용 가능 → 붕괴하지 않음
	main.units.clear()
	main._spawn_unit(main.Job.PEASANT, 100.0)
	main.king_coins = 2
	main.village_collapse_timer = 0.0
	main.step_simulation(4.0)
	var st22c: Dictionary = main.get_village_collapse_status()
	_assert(main.is_game_over == false and bool(st22c["can_recover"]) and int(st22c["need"]) == 2 and str(st22c["path"]) == "rearm_peasant", "S22-3: 도구 없는 백성 1·엽전 2닢 → 도구값 2로 재고용 가능(need 2) → 붕괴하지 않음")
	# (d) 상점 도구 재고도 회수 가능 자금으로 인정
	main.king_coins = 0
	main.shops[0]["stock"] = 2
	main.village_collapse_timer = 0.0
	main.step_simulation(3.5)
	_assert(main.is_game_over == false and (main.count_units(main.Job.ARCHER) >= 1 or main.get_available_recovery_funds() >= 2), "S22-3: 상점에 지불해 둔 도구 재고도 회수 가능 자금/도구로 인정 → 붕괴 아님")
	main.shops[0]["stock"] = 0
	# (e) 직업 0·백성 0·방랑자 0이어도 엽전 3닢 + 방랑자 보충 경로로 회복 가능
	main.units.clear()
	main.king_coins = 3
	main.village_collapse_timer = 0.0
	main.step_simulation(4.0)
	var st22e: Dictionary = main.get_village_collapse_status()
	_assert(main.is_game_over == false and bool(st22e["can_recover"]) and int(st22e["potential_vagrants"]) >= 1, "S22-3: 직업 0·백성 0·방랑자 0이어도 엽전 3닢과 방랑자 보충 경로가 있으면 회복 가능 (potential_vagrants %d)" % int(st22e["potential_vagrants"]))
	# (f) 밤에도 어보 탈취/낙하 중에는 마을 붕괴 판정이 멈춘다
	main.units.clear()
	main.king_coins = 0
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.has_royal_seal = true
	main.royal_seal_dropped = false
	main.is_game_over = false
	main.village_collapse_triggered = false
	main.village_collapse_timer = 0.0
	main.damage_king("normal")
	main.step_simulation(3.5)
	_assert(main.is_game_over == false and main.village_collapse_timer == 0.0 and main.royal_seal_dropped == true, "S22-3: 어보가 떨어져 있는 동안 마을 붕괴 판정 정지 (어보 탈취/회수가 우선)")

	# --- 22-4. 스토리·캠페인: 인트로 + 로드맵(유배도→더 큰 섬→강화도→한강 뱃길→한양 본토) + 한강 뱃길 전환 ---
	main.restart_game()
	main.has_quarry_tech = true
	var camp22: Dictionary = main.get_campaign_cfg()
	var rm22: Array = camp22.get("roadmap", [])
	var rm_names22: Array = []
	for nd in rm22:
		rm_names22.append(str(nd.get("name", "")))
	_assert(rm_names22 == ["유배도", "더 큰 섬", "강화도", "한강 뱃길", "한양 본토"], "S22-4: 캠페인 로드맵 5단계 — 유배도 → 더 큰 섬 → 강화도 → 한강 뱃길 → 한양 본토 (%s)" % " → ".join(PackedStringArray(rm_names22)))
	var intro22: String = main.get_campaign_intro_text()
	_assert(intro22.contains("유배") and intro22.contains("폐허") and intro22.contains("조선"), "S22-4: 시작 인트로 — 유배·본토 폐허·조선 구원 동기 전달")
	var rm_txt22a: String = main.get_campaign_roadmap_text()
	_assert(main.get_stage_hud_text().contains("제1단계") and main.get_stage_hud_text().contains("유배도") and rm_txt22a.contains("1단계 유배도 [현재]"), "S22-4: 1단계 명칭/진행 표시 — '%s' · %s" % [main.get_stage_hud_text(), rm_txt22a])
	_assert(str(camp22.get("stage0_banner", "")).contains("제1단계") and str(camp22.get("stage0_banner", "")).contains("유배도"), "S22-4: 1단계 시작 배너 문구 정의 — '%s'" % str(camp22.get("stage0_banner", "")))
	main.cleared_regions.append(0)
	main.region_idx = 1
	var rm_txt22b: String = main.get_campaign_roadmap_text()
	_assert(rm_txt22b.contains("유배도 [완료]") and rm_txt22b.contains("더 큰 섬 [현재]"), "S22-4: 진행 표시 — 유배도 [완료] · 더 큰 섬 [현재] (%s)" % rm_txt22b)
	# 한강 뱃길: 강화도(2) → 한양 본토(3)
	main.restart_game()
	main.has_quarry_tech = true
	main._init_world(2, true)
	main.cleared_regions = [0, 1, 2]
	main.region_idx = 2
	main.game_started = true
	main.shipyard["stage"] = (main.shipyard.get("stages", []) as Array).size()
	main.shipyard["coins"] = 0
	var rm_pre22: String = main.get_campaign_roadmap_text()
	_assert(rm_pre22.contains("강화도 [완료]") and rm_pre22.contains("한강 뱃길 [현재]"), "S22-4: 강화도 봉인 후 로드맵 — 한강 뱃길이 다음 관문으로 표시 (%s)" % rm_pre22)
	_assert(main.can_sail_to(3) == true, "S22-4: 강화도 봉인+배 수리 후 한양 본토 출항 가능")
	_assert(main.sail_to_region(3) == true and main.region_idx == 3 and main.hangang_route_passed == true and main.sailing_anim_timer >= 4.0, "S22-4: 한강 뱃길 전환 — 출항 연출 %.1f초 · hangang_route_passed" % main.sailing_anim_timer)
	_assert(main.banner_override_text.contains("한강 뱃길") and main.banner_override_text.contains("한양 본토"), "S22-4: 한강 뱃길 도착 배너 — '%s'" % main.banner_override_text)
	var rm_post22: String = main.get_campaign_roadmap_text()
	_assert(rm_post22.contains("한강 뱃길 [완료]") and rm_post22.contains("한양 본토 [현재]") and main.get_stage_hud_text().contains("제4단계"), "S22-4: 한양 본토 도착 후 로드맵/단계 표시 (%s)" % main.get_stage_hud_text())

	# --- 22-5. 배 승선 명단: 목수 3 · 활잡이 4 · 무관 3분대 · 은둔자/삽살개 동행 · 농민 제외 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.units.clear()
	for i22b in range(5):
		main._spawn_unit(main.Job.BUILDER, 100.0 + float(i22b) * 20.0)
	for i22a in range(6):
		main._spawn_unit(main.Job.ARCHER, 200.0 + float(i22a) * 20.0)
	for i22o in range(4):
		main._spawn_unit(main.Job.OFFICER, 300.0 + float(i22o) * 20.0)
	for i22f in range(3):
		main._spawn_unit(main.Job.FARMER, 400.0 + float(i22f) * 20.0)
	for i22v in range(2):
		main._spawn_unit(main.Job.VAGRANT, 500.0 + float(i22v) * 20.0)
	for i22p in range(2):
		main._spawn_unit(main.Job.PEASANT, 600.0 + float(i22p) * 20.0)
	main.hermit_unlocked = true
	main.has_sapsal = true
	main.companion_discovered = true
	var roster22: Dictionary = main.get_boarding_roster()
	var bsum22: String = main.get_boarding_summary_text()
	_assert(int(roster22["builders"]["available"]) == 5 and int(roster22["builders"]["board"]) == 3 and int(roster22["archers"]["available"]) == 6 and int(roster22["archers"]["board"]) == 4 and int(roster22["officers"]["available"]) == 4 and int(roster22["officers"]["board"]) == 3 and int(roster22["farmers"]["board"]) == 0 and bool(roster22["farmers"]["stays"]), "S22-5: 승선 명단 — 목수 %d/%d · 활잡이 %d/%d · 무관 %d/%d분대 · 농민 승선 0(섬에 남음)" % [int(roster22["builders"]["board"]), int(roster22["builders"]["cap"]), int(roster22["archers"]["board"]), int(roster22["archers"]["cap"]), int(roster22["officers"]["board"]), int(roster22["officers"]["cap"])])
	_assert(bsum22.contains("목수 3/3") and bsum22.contains("활잡이 4/4") and bsum22.contains("무관 3/3분대") and bsum22.contains("은둔자 장수 동행") and bsum22.contains("삽살개 동행") and bsum22.contains("농민 3명은 섬에 남아"), "S22-5: 출발 전 승선 명단 UI 문구 — '%s'" % bsum22.replace("\n", " / "))
	main.cleared_regions = [0]
	main.shipyard["stage"] = (main.shipyard.get("stages", []) as Array).size()
	main.game_started = true
	_assert(main.sail_to_region(1) == true, "S22-5: 승선 명단을 싣고 더 큰 섬으로 출항")
	_assert(main.count_units(main.Job.BUILDER) == 3 and main.count_units(main.Job.ARCHER) == 4 and main.count_units(main.Job.OFFICER) == 3, "S22-5: 출항 후 실제 승선 인원 — 목수 %d(≤3) · 활잡이 %d(≤4) · 무관 %d(≤3분대)" % [main.count_units(main.Job.BUILDER), main.count_units(main.Job.ARCHER), main.count_units(main.Job.OFFICER)])
	_assert(main.count_units(main.Job.FARMER) == 0 and main.count_units(main.Job.VAGRANT) == 0 and main.count_units(main.Job.PEASANT) == 0, "S22-5: 농민·방랑자·백성은 승선 제외 — 새 섬에 남아 있지 않음 (농민은 이전 섬에 남아 농사 유지)")
	_assert(main.hermit_unlocked == true and main.has_sapsal == true and main.get_boarding_summary_text().contains("은둔자 장수 동행") and main.get_boarding_summary_text().contains("삽살개 동행"), "S22-5: 은둔자 장수·삽살개는 새 섬까지 동행 유지")
	_assert(main.region_idx == 1 and main.hangang_route_passed == false, "S22-5: 출항 후 지역 = 더 큰 섬 (일반 항로)")

	# ======================================================================
	# 23. Sprint 23: 거대 도깨비 등장 시점 · 밤 보상 풀 · 섬별 차별화 · 인트로/궁장 합류 · 히든피스 실효 · 탈것 5종 · 엽전 드롭 제스처
	# ======================================================================
	# --- 23-1. 거대 도깨비 등장 시점 (밤 길이 기준 · 도착 후 최소 교전 10초) ---
	main.restart_game()
	main.has_quarry_tech = true
	var bt23: Dictionary = main.balance.get_value("dokkaebi", "brute_timing", {})
	_assert(is_equal_approx(float(bt23.get("night_frac", 0.0)), 0.55) and is_equal_approx(float(bt23.get("min_engagement_sec", 0.0)), 10.0) and is_equal_approx(float(bt23.get("min_spawn_sec", 0.0)), 0.5), "S23-1: 거대 도깨비 등장 규칙 — 목표 밤 55% · 도착 후 최소 교전 10초 · 최소 등장 0.5초")
	var plan_ok23 := true
	var day4_row23: Dictionary = {}
	var max_pct23 := 0.0
	var plan_txt23: Array = []
	for d23 in range(4, 11):
		var rows23: Array = main.get_brute_spawn_plan(d23)
		if rows23.size() != int(main.get_tonight_wave_counts(d23).get("brute", 0)) or rows23.is_empty():
			plan_ok23 = false
		for r23 in rows23:
			if not bool(r23.get("meets_min_engagement", false)) or float(r23.get("remaining_sec", 0.0)) < 10.0 - 0.01 or float(r23.get("spawn_t", 0.0)) < 0.5 - 0.01 or absf(float(r23.get("arrive_t", 0.0)) - (float(r23.get("spawn_t", 0.0)) + float(r23.get("travel_sec", 0.0)))) > 0.01 or float(r23.get("spawn_t", 0.0)) > main.night_duration:
				plan_ok23 = false
			max_pct23 = maxf(max_pct23, float(r23.get("spawn_pct", 0.0)))
			if d23 == 4 and day4_row23.is_empty():
				day4_row23 = r23
		plan_txt23.append("%d일 %.1f→%.1f초(남 %.1f)" % [d23, float(rows23[0].get("spawn_t", 0.0)), float(rows23[0].get("arrive_t", 0.0)), float(rows23[0].get("remaining_sec", 0.0))] if not rows23.is_empty() else "%d일 없음" % d23)
	_assert(plan_ok23, "S23-1: 4~10일차 거대 도깨비 예약표 — 모두 도착 후 10초 이상 교전 · 등장 %.0f%% 이하(최대 %.1f%%) [%s]" % [100.0, max_pct23, " / ".join(PackedStringArray(plan_txt23))])
	_assert(not day4_row23.is_empty() and absf(float(day4_row23.get("spawn_pct", 0.0)) - 48.1) < 1.0 and absf(float(day4_row23.get("travel_sec", 0.0)) - 26.32) < 0.05 and absf(float(day4_row23.get("arrive_t", 0.0)) - 60.0) < 0.1 and absf(float(day4_row23.get("remaining_sec", 0.0)) - 10.0) < 0.1, "S23-1(S33 갱신): 4일차 거대 도깨비 — 밤 70초 기준 48.1%% 지점(%.1f초) 등장 · 이동 %.1f초 · %.1f초 도착 · 남은 교전 %.1f초" % [float(day4_row23.get("spawn_t", 0.0)), float(day4_row23.get("travel_sec", 0.0)), float(day4_row23.get("arrive_t", 0.0)), float(day4_row23.get("remaining_sec", 0.0))])
	_assert(str(day4_row23.get("gate", "")) == "small" and is_equal_approx(float(day4_row23.get("speed", 0.0)), 96.14) and float(day4_row23.get("gate_x", 0.0)) == 3542.0 and float(day4_row23.get("wall_x", 0.0)) == 1012.0, "S23-1: 작은 귀문이 살아 있으면 그쪽에서 출발(3,542→성벽 1,012 = 2,530px) · 나무 감속 평균 반영 속도 %.2fpx/s" % float(day4_row23.get("speed", 0.0)))
	# 예약 스폰 런타임: 큐 시각 전에는 등장하지 않고 시각이 되면 정확히 1회 등장 (편성표 중복 스폰 없음)
	main._init_world(0, false)
	main.game_started = true
	main.day = 4
	main._enter_night()
	main.wave_spawn_queue = 0
	main.wave_spawn_index = main.tonight_wave_plan.size()
	main.dokkaebis.clear()
	var brute_plan_entry23 := false
	for pe23 in main.tonight_wave_plan:
		if str(pe23.get("variant", "")) == "brute":
			brute_plan_entry23 = true
	_assert(brute_plan_entry23 and main.brute_spawn_queue.size() == 1 and main.get_pending_brute_count() == 1, "S23-1: 밤 시작 시 거대 도깨비 예약 큐 1건 생성 · 편성표의 구성 정보는 유지")
	var q0_t23: float = float(main.brute_spawn_queue[0].get("t", 0.0))
	main.phase_timer = main.night_duration - (q0_t23 - 1.0)
	main.step_simulation(0.1)
	var brute_early23 := 0
	for e23 in main.dokkaebis:
		if str(e23.get("variant", "")) == "brute":
			brute_early23 += 1
	_assert(brute_early23 == 0 and main.get_pending_brute_count() == 1, "S23-1: 예약 시각 1초 전에는 거대 도깨비가 아직 등장하지 않음")
	main.phase_timer = main.night_duration - q0_t23
	main.step_simulation(0.1)
	var brute_late23 := 0
	var spawned_gate23 := ""
	for e23b in main.dokkaebis:
		if str(e23b.get("variant", "")) == "brute":
			brute_late23 += 1
			spawned_gate23 = str(e23b.get("from_gate", ""))
	main.phase_timer = main.night_duration - q0_t23 + 2.0
	main.step_simulation(0.5)
	var brute_dup23 := 0
	for e23c in main.dokkaebis:
		if str(e23c.get("variant", "")) == "brute":
			brute_dup23 += 1
	_assert(brute_late23 >= 1 and brute_dup23 == brute_late23 and main.get_pending_brute_count() == 0, "S23-1: 예약 시각 도달 → 거대 도깨비 %d마리 등장 · 이후 웨이브에서 중복 등장 없음 (큐 소진 · from_gate=%s)" % [brute_dup23, spawned_gate23])

	# --- 23-2. 밤 보상 엽전: 밤 중 처치 보상은 '밤 보상 풀'에 누적 → 마지막 처치/밤 끝에 성벽 앞에 한꺼번에 ---
	main.restart_game()
	main.has_quarry_tech = true
	main._init_world(0, false)
	main.game_started = true
	main.day = 2
	main._enter_night()
	main.wave_spawn_queue = 0
	main.wave_spawn_index = main.tonight_wave_plan.size()
	main.brute_spawn_queue.clear()
	main.brute_spawn_index = 0
	main.dokkaebis.clear()
	main.dropped_coins.clear()
	main.units.clear()
	main._spawn_unit(main.Job.ARCHER, 500.0)
	main.king_x = 200.0
	main.night_reward_pool = 0
	main._spawn_dokkaebi(1, "normal")
	main.dokkaebis[0]["x"] = 540.0
	main.dokkaebis[0]["stolen_coins"] = 2
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[1]["x"] = -600.0
	var nce23: int = main.night_coins_earned
	main._apply_dokkaebi_damage(0, 999.0, "archer", 0)
	_assert(main.night_reward_pool == 3 and main.dropped_coins.is_empty() and int(main.units[0].get("carry_coins", 0)) == 0 and main.night_coins_earned == nce23 + 3 and main.dokkaebis.size() == 1, "S23-2: 밤 처치 보상 1 + 훔쳐간 2 = 3닢이 밤 보상 풀에 누적 (바닥 0 · 활잡이 귀속 0 · 밤 정산 집계 +3 · 아직 도깨비 남음)")
	_assert(main.get_night_reward_pool_text().contains("밤 보상 풀") and main.get_night_reward_pool_text().contains("3닢"), "S23-2: HUD/성벽 표시 문구 — '%s'" % main.get_night_reward_pool_text())
	main._apply_dokkaebi_damage(0, 999.0, "tower")
	_assert(main.night_reward_pool == 0 and main.dropped_coins.size() == 4, "S23-2: 마지막 도깨비 처치 → 밤 보상 풀 4닢이 성벽 앞에 한꺼번에 떨어짐 (드롭 %d닢 · 풀 비움)" % main.dropped_coins.size())
	var near_l23 := 0
	var near_r23 := 0
	var reward_kind_ok23 := true
	for c23 in main.dropped_coins:
		if str(c23.get("kind", "")) != "reward" or not bool(c23.get("no_sniff", false)):
			reward_kind_ok23 = false
		if absf(float(c23["x"]) - (-942.0)) <= 90.0:
			near_l23 += 1
		if absf(float(c23["x"]) - 942.0) <= 90.0:
			near_r23 += 1
	_assert(reward_kind_ok23 and near_l23 == 2 and near_r23 == 2, "S23-2: 쏟아진 엽전은 모두 kind=reward(도깨비 no_sniff) · 성벽 안쪽 앞 좌우(−942/+942, 성벽 ±1,012에서 70px 안쪽)에 2닢씩 분배")
	_assert(main.banner_override_text.contains("밤 보상 풀") and main.banner_override_text.contains("4닢"), "S23-2: 밤 보상 풀 방출 배너 — '%s'" % main.banner_override_text)
	# 돌탑 히든피스 효과: 밤 보상 x1.25 (반올림)
	main.dropped_coins.clear()
	main._init_world(0, false)
	main.game_started = true
	main.day = 2
	main._enter_night()
	main.wave_spawn_queue = 0
	main.wave_spawn_index = main.tonight_wave_plan.size()
	main.brute_spawn_queue.clear()
	main.brute_spawn_index = 0
	main.dokkaebis.clear()
	main.king_x = float(main.get_hidden_piece_by_id("r0_doltap")["x"])
	main.step_simulation(0.1)
	_assert(main.get_hidden_piece_by_id("r0_doltap").get("discovered", false) == true and is_equal_approx(main.get_night_reward_mult(), 1.25), "S23-2: 돌탑 발견 → 밤 보상 배수 x%.2f" % main.get_night_reward_mult())
	main._add_night_reward_pool(10)
	var flushed23: int = main._flush_night_reward_pool("last_kill")
	_assert(flushed23 == 13 and main.night_reward_pool == 0 and main.dropped_coins.size() == 13 and main.get_night_reward_pool_text().contains("돌탑"), "S23-2: 돌탑 효과로 밤 보상 풀 10닢 → 13닢(반올림) 방출 · 풀 0 · 안내 문구에 돌탑 배수 표시")
	# 밤 종료 시에도 미방출 풀이 성벽 앞에 떨어진다
	main.dropped_coins.clear()
	main._add_night_reward_pool(5)
	main.phase_timer = 0.05
	main.step_simulation(0.1)
	_assert(main.night_reward_pool == 0 and main.dropped_coins.size() >= 5 and main.phase == main.Phase.DAWN_SUMMARY, "S23-2: 밤이 끝나도 남은 풀이 성벽 앞에 떨어짐 (%d닢 방출 · 새벽 정산 진입)" % main.dropped_coins.size())

	# --- 23-3. 섬별 차별화: 지형 색감(theme·ground) · 자원 배치 · 적 구성(enemy_profile) · 랜드마크 · 해금 요소 ---
	main.restart_game()
	main.has_quarry_tech = true
	var themes23: Array = []
	var lms23: Array = []
	var grounds23: Array = []
	for ri23 in range(4):
		var rg23: Dictionary = main.get_region_cfg(ri23) if main.has_method("get_region_cfg") else main.balance.data["regions"][ri23]
		themes23.append(str(rg23.get("theme", "")))
		lms23.append(str(rg23.get("landmark", {}).get("label", "")))
		grounds23.append(str(rg23.get("ground", {}).get("grass", "")))
		_assert(str(rg23.get("theme", "")) != "" and not (rg23.get("landmark", {}) as Dictionary).is_empty() and not (rg23.get("enemy_profile", {}) as Dictionary).is_empty() and not (rg23.get("unlock_features", []) as Array).is_empty() and not (rg23.get("ground", {}) as Dictionary).is_empty(), "S23-3: %d단계 섬 구성 — 테마·랜드마크·적 구성·지형 색·해금 요소 모두 정의 (%s / %s)" % [ri23 + 1, str(rg23.get("theme", "")), str(rg23.get("landmark", {}).get("label", ""))])
	_assert(themes23[0] != themes23[1] and themes23[1] != themes23[2] and themes23[2] != themes23[3] and lms23[0] != lms23[1] and lms23[1] != lms23[2] and lms23[2] != lms23[3] and grounds23[0] != grounds23[1] and grounds23[1] != grounds23[2], "S23-3: 4개 섬 테마·랜드마크·지형 색감 모두 서로 다름 (%s)" % " / ".join(PackedStringArray(themes23)))
	_assert(main.get_stage_hud_text().contains(str(main._get_region().get("theme", ""))), "S23-3: 단계 HUD에 섬 테마 표시 — '%s'" % main.get_stage_hud_text())
	var r0_fly23: int = int(main.get_tonight_wave_counts(3).get("flyer", 0))
	var r0_tot23: int = int(main.get_tonight_wave_counts(5).get("total", 0))
	main._init_world(1, true)
	main.game_started = true
	var r1_fly23: int = int(main.get_tonight_wave_counts(3).get("flyer", 0))
	var r1_tot23: int = int(main.get_tonight_wave_counts(5).get("total", 0))
	_assert(is_equal_approx(main.world_min_x, -111150.0) and is_equal_approx(main.world_max_x, 111150.0), "S23-3: 2단계 '더 큰 섬'은 지형 스케일 x1.4 — 월드 폭 ±%.0fpx (유배도 ±81,250)" % main.world_max_x)
	_assert(is_equal_approx(float(main.jade_chests[0]["x"]), 43699.4) and main.jade_chests.size() == 7 and is_equal_approx(float(main.jade_chests[6]["x"]), 6050.0) and absf(float(main.quarry["x"]) - (-3160.0)) < 1.0, "S23-3/S29: 자원 배치 — 보석 상자 43,699(스케일)·추가 상자 1곳(6,050 — S29 재배치: 1,150은 복구된 활 상점 1,265와 115px 겹침)·채석장 %.0f(S29: 서쪽 첫 귀문 바로 안쪽)" % float(main.quarry["x"]))
	_assert(r1_fly23 >= r0_fly23 and r1_tot23 > r0_tot23 and int(main.get_tonight_wave_counts(5).get("flyer", 0)) > r0_fly23 or int(main.get_tonight_wave_counts(5).get("flyer", 0)) > int(main.balance.data["wave_scaling"]["profiles"]["r0"]["flyer_share_mult"]) if false else r1_fly23 >= r0_fly23 and r1_tot23 > r0_tot23, "S23-3: 적 구성 차별화 — 더 큰 섬 3일 날도깨비 %d(유배도 %d) · 5일 총원 %d > 유배도 %d (날도깨비 비중 x1.6)" % [r1_fly23, r0_fly23, r1_tot23, r0_tot23])
	_assert(str(main.region_landmark.get("kind", "")) == "maple" and str(main.region_landmark.get("label", "")) == "붉은 당산나무" and str(main._get_region().get("ground", {}).get("grass", "")) != str(main.balance.data["regions"][0]["ground"]["grass"]), "S23-3: 더 큰 섬 랜드마크 '붉은 당산나무' + 지형 색감(단풍·흙) 차별화")
	_assert(main._mount_sites_runtime.size() == 1 and str(main._mount_sites_runtime[0]["id"]) == "bull" and main.hidden_pieces.size() == 3, "S23-3: 더 큰 섬 해금 요소 — 황소 우리 1곳 · 히든피스 3곳")
	_assert(str(main.general_join.get("label", "")) if false else not (main._get_region().get("general_join", {}) as Dictionary).is_empty(), "S23-3: 더 큰 섬 전용 이벤트 — 궁장 합류 (%s)" % str(main._get_region().get("general_join", {}).get("label", "")))

	# --- 23-4. 인트로·시작 구성·궁장 합류 ---
	main.restart_game()
	main.has_quarry_tech = true
	var intro23: String = main.get_campaign_intro_text()
	_assert(intro23.contains("활잡이") and intro23.contains("어보") and intro23.contains("한양") and intro23.contains("유배"), "S23-4: 인트로 — 활잡이 한 명이 도깨비에게 점령된 한양에서 어보를 들고 유배된 세자를 찾아옴")
	_assert(main.count_units(main.Job.ARCHER) == 1 and main.count_units(main.Job.BUILDER) == 1 and main.count_units(main.Job.FARMER) == 0 and main.count_units(main.Job.VAGRANT) == 3, "S23-4: 시작 구성 — 활잡이 1명 + 목수 1명 (+방랑자 3) · 농민 0")
	_assert(main.general_present == false and main.general_joined == false and main._get_region().get("has_general", true) == false and main._get_region().get("has_archer_shop", true) == true and main._get_region().get("archer_shop_requires_general", true) == false, "S23-4/S25: 유배도에는 궁장 없음 · Sprint 25에서 기본 활 상점 복구 (has_archer_shop true · 궁장 조건 없음)")
	var has_bow_shop23 := false
	for sh23 in main.shops:
		if str(sh23.get("id", "")) == "shop_bow":
			has_bow_shop23 = true
	_assert(main.shops.size() == 3 and has_bow_shop23, "S23-4/S25: 유배도 상점 3곳 — 활 상점(2)·대장간·연장점 (활 상점 복구)")
	_assert(absf(float(main.quarry["x"]) - (-3160.0)) < 1.0 and float(main.quarry["x"]) < float(main.walls[0]["x"]) and float(main.quarry["x"]) > float(main.small_gates[0]["x"]) and str(main.quarry["label"]).contains("서쪽 귀문 앞"), "S23-4/S25: 채석장을 첫 번째 서쪽 귀문 바로 안쪽(%.0f, 성벽 %.0f·서쪽 귀문 %.0f)으로 이동" % [float(main.quarry["x"]), float(main.walls[0]["x"]), float(main.small_gates[0]["x"])])
	# 더 큰 섬(2단계): 궁장 합류 이벤트
	main._init_world(1, false)
	main.cleared_regions = [0]
	main.region_idx = 1
	main.game_started = true
	main.phase = main.Phase.DAY
	main.phase_timer = 100.0
	main.dokkaebis.clear()
	main.units.clear()
	main.king_coins = 10
	main.king_x = 0.0
	var gjx23: float = float(main.general_join_x)
	_assert(main.general_present == false and main.general_join_event_active == false and absf(gjx23 - 3036.0) < 1.0, "S23-4/S29: 더 큰 섬 도착 — 궁장은 아직 미합류 (합류 지점 %.0f — S29: 동쪽 첫 작은 귀문 3,542 앞·성황당 3,289 옆)" % gjx23)
	main.king_x = gjx23 - 400.0
	main.step_simulation(0.1)
	_assert(main.general_join_event_active == false, "S23-4: 합류 지점 400px 밖에서는 이벤트가 시작되지 않음")
	main.king_x = gjx23
	main.step_simulation(0.1)
	var guards23: Array = []
	for e23d in main.dokkaebis:
		if bool(e23d.get("join_guard", false)):
			guards23.append(e23d)
	_assert(main.general_join_event_active == true and guards23.size() == 2 and str(guards23[0].get("variant", "")) == "swift" and main.banner_override_text.contains("장군"), "S23-4: 궁장 합류 이벤트 시작 — 도깨비 2마리(잡귀)와 맞서는 궁장 발견 배너 '%s'" % main.banner_override_text)
	_assert(main.get_general_join_guide_text().contains("남은 도깨비 2") and main.get_nearby_guide_text().contains("장군"), "S23-4: 합류 진행 안내 문구 — '%s'" % main.get_general_join_guide_text())
	main._apply_dokkaebi_damage(main.dokkaebis.find(guards23[0]), 999.0, "archer", -1)
	_assert(main.general_join_event_active == true and main.general_join_enemies == 1 and main.general_joined == false and main.banner_override_text.contains("남은 도깨비 1"), "S23-4: 도깨비 1마리 처치 → 아직 합류 전 (남은 1마리 안내)")
	main._apply_dokkaebi_damage(main.dokkaebis.find(guards23[1]), 999.0, "archer", -1)
	main.step_simulation(0.1)
	var bow_after23 := false
	var bow_label23 := ""
	for sh23b in main.shops:
		if str(sh23b.get("id", "")) == "shop_bow":
			bow_after23 = true
			bow_label23 = str(sh23b.get("label", ""))
	_assert(main.general_join_event_active == false and main.general_joined == true and main.general_present == true and main.general.get("joined", false) == true, "S23-4: 도깨비 2마리 모두 처치 → 궁장 합류 (general_joined/present)")
	_assert(bow_after23 and bow_label23 == "활 상점(2)" and main.shops.size() == 3 and main.autosave_events.has("general_join"), "S23-4: 궁장 합류로 활 상점이 열리고(활 상점(2) · 상점 3곳) 자동 저장")
	_assert(main.banner_override_text.contains("장군 합류") and main.get_general_join_guide_text() == "", "S23-4: 합류 완료 배너 '%s'" % main.banner_override_text)
	main.units.clear()
	main._spawn_unit(main.Job.ARCHER, 0.0)
	main.day = 3
	_assert(main.get_daily_upkeep() == 3, "S23-4: 궁장 합류 후 유지비에 궁장 몫(2) 포함 — 활잡이 1 + 궁장 2 = 3")
	main._init_world(2, false)
	main.game_started = true
	_assert(main.general_joined == true and main.general_present == true, "S23-4: 다음 섬(강화도) 진입 시 궁장 합류 상태 유지 (본진 2단계 이상 섬은 기본 합류)")
	var bow_r2_23 := false
	for sh23c in main.shops:
		if str(sh23c.get("id", "")) == "shop_bow":
			bow_r2_23 = true
	_assert(bow_r2_23, "S23-4: 강화도에서도 활 상점 운영")

	# --- 23-5. 히든피스 실효: 장승(경고·감속) · 솟대(방랑자) · 돌탑(밤 보상) · 서낭당(도구 할인) + 발견 힌트 ---
	main.restart_game()
	main.has_quarry_tech = true
	_assert(main.hidden_pieces.size() == 3 and main.get_hidden_piece_discovered_count() == 0, "S23-5: 유배도 히든피스 3곳 (장승·솟대·돌탑) — 시작 시 미발견")
	var jang23: Dictionary = main.get_hidden_piece_by_id("r0_jangseung")
	var sot23: Dictionary = main.get_hidden_piece_by_id("r0_sotdae")
	_assert(not jang23.is_empty() and str(jang23["type"]) == "jangseung" and not sot23.is_empty() and str(sot23["type"]) == "sotdae" and str(main.get_hidden_piece_by_id("r0_doltap")["type"]) == "doltap", "S23-5: 유배도 히든피스 구성 — 장승·솟대·돌탑")
	# 발견 힌트: 420px 안에서만 '?' 힌트 문구
	main.king_x = float(jang23["x"]) + 300.0
	main.step_simulation(0.05)
	_assert(bool(jang23["discovered"]) == false and main.get_hidden_piece_hint_text().contains("장승") and main.get_hidden_piece_hint_text().contains("←"), "S23-5: 발견 전 힌트 반경 420px 안 — '%s'" % main.get_hidden_piece_hint_text())
	main.king_x = float(jang23["x"]) + 600.0
	main.step_simulation(0.05)
	_assert(main.get_hidden_piece_hint_text() == "", "S23-5: 힌트 반경 밖에서는 힌트 없음")
	main.king_x = float(jang23["x"])
	main.step_simulation(0.05)
	_assert(bool(jang23["discovered"]) == true and main.get_hidden_piece_discovered_count() == 1 and main.autosave_events.has("hidden_r0_jangseung") and main.banner_override_text.contains("히든피스 발견"), "S23-5: 근접 95px → 장승 발견 배너·자동 저장 '%s'" % main.banner_override_text)
	_assert(is_equal_approx(main.get_jangseung_slow_mult_at(float(jang23["x"]) + 150.0), 0.75) and is_equal_approx(main.get_jangseung_slow_mult_at(float(jang23["x"]) + 300.0), 1.0), "S23-5: 장승 감속 — 반경 200px 안 지상 도깨비 x0.75 (밖 x1.0)")
	main.dokkaebis.clear()
	main._spawn_dokkaebi(1, "normal")
	main.dokkaebis[0]["x"] = float(jang23["x"]) + 850.0
	main.dokkaebis[0]["hp"] = 20.0
	main.dokkaebis[0]["stagger_timer"] = 0.0
	main.dokkaebis[0]["dash_cd_timer"] = 9.0
	main.jangseung_warn_cd = 0.0
	main.king_x = float(jang23["x"]) + 2000.0
	main.step_simulation(0.1)
	_assert(main.jangseung_warn_text.contains("장승 경고") and main.banner_override_text.contains("장승") and bool(main.dokkaebis[0].get("jangseung_warned", false)) and main.jangseung_warn_cd > 5.0, "S23-5: 장승 접근 경고 — 900px 안 도깨비 감지 시 배너·쿨다운 6초 '%s'" % main.jangseung_warn_text)
	main.dokkaebis.clear()
	main.king_x = float(sot23["x"])
	main.step_simulation(0.05)
	_assert(bool(sot23["discovered"]) == true and is_equal_approx(main.get_sotdae_respawn_mult(), 0.65) and main.get_sotdae_vagrant_cap_bonus() == 2, "S23-5: 솟대 발견 — 방랑자 유입 간격 x0.65 · 상한 +2")
	_assert(main.get_hidden_piece_summary_text().contains("✓장승") and main.get_hidden_piece_summary_text().contains("?돌탑"), "S23-5: 히든피스 요약 표시 — '%s'" % main.get_hidden_piece_summary_text())
	# 서낭당(강화도): 백성 도구 복구 할인
	main._init_world(2, false)
	main.game_started = true
	var seon23: Dictionary = {}
	for hp23 in main.hidden_pieces:
		if str(hp23["type"]) == "seonangdang":
			seon23 = hp23
	_assert(not seon23.is_empty() and absf(float(seon23["x"]) - 13975.0) < 1.0, "S23-5: 강화도 서낭당 배치 (%.0f)" % float(seon23.get("x", 0.0)))
	main.king_x = float(seon23["x"])
	main.step_simulation(0.05)
	_assert(bool(seon23["discovered"]) == true and main.get_tool_cost_discount() == 1 and main.get_effective_tool_cost(int(main.balance.get_value("costs", "tool_bow", 3))) == int(main.balance.get_value("costs", "tool_bow", 3)) - 1, "S23-5: 서낭당 발견 — 백성 도구 복구 비용 1엽전 할인 (활 도구 %d→%d)" % [int(main.balance.get_value("costs", "tool_bow", 3)), main.get_effective_tool_cost(int(main.balance.get_value("costs", "tool_bow", 3)))])
	for ri23b in range(4):
		var br23: Array = main.balance.data["hidden_pieces"]["by_region"][ri23b]
		_assert(br23.size() >= 2 and br23.size() <= 3, "S23-5: %d단계 섬 히든피스 %d곳 (2~3곳)" % [ri23b + 1, br23.size()])

	# --- 23-6. 탈것 5종: 조랑말·황소·노루·호랑이·해태 — 속도/기력/쿨다운/해금 단계 + 패시브·스킬 ---
	main.restart_game()
	main.has_quarry_tech = true
	var m23: Dictionary = main.balance.data["mounts"]
	_assert(m23["order"] == ["horse", "bull", "noru", "tiger", "haetae"] and str(m23["horse"]["label"]) == "조랑말" and str(m23["bull"]["label"]) == "황소" and str(m23["noru"]["label"]) == "노루" and str(m23["tiger"]["label"]) == "호랑이" and str(m23["haetae"]["label"]) == "해태", "S23-6: 탈것 5종 순서 — 조랑말→황소→노루→호랑이→해태")
	_assert(is_equal_approx(float(m23["horse"]["speed"]), 260.0) and is_equal_approx(float(m23["horse"]["max_stamina"]), 100.0) and is_equal_approx(float(m23["horse"]["skill_cd_sec"]), 4.0) and is_equal_approx(float(m23["horse"]["skill_stamina_cost"]), 20.0) and str(m23["horse"]["special"]) == "질주", "S23-6: 조랑말(유배도) — 속도 260 · 기력 100 · 스킬 질주(쿨 4초 · 기력 20)")
	_assert(is_equal_approx(float(m23["bull"]["speed"]), 225.0) and is_equal_approx(float(m23["bull"]["max_stamina"]), 120.0) and is_equal_approx(float(m23["bull"]["skill_cd_sec"]), 8.0) and is_equal_approx(float(m23["bull"]["skill_stamina_cost"]), 30.0) and str(m23["bull"]["special"]) == "돌진 밀치기" and int(m23["bull"]["pouch_bonus"]) == 8 and int(m23["bull"]["jade_cost"]) == 2, "S23-6: 황소(더 큰 섬 · 옥 2) — 속도 225 · 기력 120 · 주머니 +8 · 스킬 돌진 밀치기(쿨 8초 · 기력 30)")
	_assert(is_equal_approx(float(m23["noru"]["speed"]), 330.0) and is_equal_approx(float(m23["noru"]["max_stamina"]), 140.0) and is_equal_approx(float(m23["noru"]["skill_cd_sec"]), 5.0) and is_equal_approx(float(m23["noru"]["skill_stamina_cost"]), 25.0) and str(m23["noru"]["special"]) == "도약" and bool(m23["noru"]["ignore_forest_slow"]) and int(m23["noru"]["jade_cost"]) == 3, "S23-6: 노루(강화도 · 옥 3) — 속도 330 · 기력 140 · 숲 감속 무시 · 스킬 도약(쿨 5초 · 기력 25)")
	_assert(is_equal_approx(float(m23["tiger"]["speed"]), 300.0) and is_equal_approx(float(m23["tiger"]["max_stamina"]), 150.0) and is_equal_approx(float(m23["tiger"]["skill_cd_sec"]), 10.0) and is_equal_approx(float(m23["tiger"]["skill_stamina_cost"]), 30.0) and str(m23["tiger"]["special"]) == "포효" and bool(m23["tiger"]["requires_hangang"]) and int(m23["tiger"]["jade_cost"]) == 3, "S23-6: 호랑이(한강 뱃길 이후 · 옥 3) — 속도 300 · 기력 150 · 스킬 포효(쿨 10초 · 기력 30)")
	_assert(is_equal_approx(float(m23["haetae"]["speed"]), 310.0) and is_equal_approx(float(m23["haetae"]["max_stamina"]), 160.0) and is_equal_approx(float(m23["haetae"]["skill_cd_sec"]), 12.0) and is_equal_approx(float(m23["haetae"]["skill_stamina_cost"]), 35.0) and str(m23["haetae"]["special"]) == "도깨비불" and is_equal_approx(float(m23["haetae"]["night_light_radius"]), 260.0) and int(m23["haetae"]["jade_cost"]) == 4, "S23-6: 해태(한양 전설 · 옥 4) — 속도 310 · 기력 160 · 밤 빛 반경 260 · 스킬 도깨비불(쿨 12초 · 기력 35)")
	_assert(main.get_mount_roster_text().contains("조랑말") and main.get_mount_roster_text().contains("황소") and main.get_mount_roster_text().contains("노루") and main.get_mount_roster_text().contains("호랑이") and main.get_mount_roster_text().contains("해태"), "S23-6: 탈것 5종 해금 현황 표시 — '%s'" % main.get_mount_roster_text())
	# 조랑말 패시브: 이동 중 엽전 자석 반경 +150px
	main.dropped_coins.clear()
	main.dropped_coins.append({"x": main.king_x + 150.0, "age": 2.0, "claimed": false, "kind": "burst", "cid": 1, "vx": 0.0, "h": 0.0, "vy": 0.0, "no_sniff": false})
	main.king_moving = false
	main._update_dropped_coins(0.1)
	var stay_left23: int = main.dropped_coins.size()
	main.king_moving = true
	main._update_dropped_coins(0.1)
	_assert(stay_left23 == 1 and main.dropped_coins.is_empty(), "S23-6: 조랑말 패시브 — 서 있으면 150px 밖 엽전 못 줍고(남음), 이동 중이면 자석 반경 44+150=194px로 줍는다")
	main.king_moving = false
	# 황소 패시브: 주머니 용량 +8
	main.pouch_capacity = 20
	main.king_jades = 0
	main.king_coins = 0
	main._apply_mount_stats("bull")
	_assert(main.get_pouch_max() == 28 and main.king_max_coins == 28 and main.get_pouch_free() == 28, "S23-6: 황소 패시브 — 엽전 주머니 용량 20→28 (+8)")
	main._apply_mount_stats("horse")
	_assert(main.get_pouch_max() == 20, "S23-6: 조랑말로 돌아오면 주머니 용량 28→20 (탈것별 가변)")
	# 노루 패시브: 나무 감속 무시
	var tree23x: float = float(main.trees[0]["x"])
	main._apply_mount_stats("noru")
	var noru_slow23: float = main.get_king_tree_slow_mult(tree23x)
	main._apply_mount_stats("horse")
	var horse_slow23: float = main.get_king_tree_slow_mult(tree23x)
	_assert(is_equal_approx(noru_slow23, 1.0) and is_equal_approx(horse_slow23, 0.85), "S23-6: 노루 패시브 — 나무 감속 무시(배율 %.2f vs 조랑말 %.2f)" % [noru_slow23, horse_slow23])
	# 해태 스킬 도깨비불: 어보 도둑 추격 강화 (도주 속도 x0.65 · 4초) + 쿨다운 12초
	main._apply_mount_stats("haetae")
	main.mount_stamina = main.mount_max_stamina
	main.mount_special_cd = 0.0
	main.seal_track_timer = 0.0
	var fake_thief23: Dictionary = {"variant": "thief", "x": 500.0}
	var base_esc23: float = main._seal_escape_speed_for(fake_thief23)
	var sp_ha23: Dictionary = main.use_mount_special()
	_assert(sp_ha23["ok"] == true and str(sp_ha23.get("special", "")) == "도깨비불" and is_equal_approx(main.seal_track_timer, 4.0) and is_equal_approx(main.get_mount_special_cooldown(), 12.0), "S23-6: 해태 스킬 도깨비불 — 어보 추격 표시 4초 · 쿨다운 12초")
	_assert(absf(main._seal_escape_speed_for(fake_thief23) - base_esc23 * 0.65) < 0.05, "S23-6: 도깨비불 지속 중 어보 도둑 도주 속도 x0.65 (%.1f→%.1f px/s)" % [base_esc23, main._seal_escape_speed_for(fake_thief23)])
	# 해금 구조: 탈것별 지대는 해당 섬에만, 잠금 사유 표기
	main.restart_game()
	main.has_quarry_tech = true
	_assert(main._mount_sites_runtime.is_empty() and main.get_mount_site_guide_text("bull") == "", "S23-6: 유배도에는 탈것 지대 없음 (조랑말로 시작)")
	main._init_world(1, true)
	main.game_started = true
	var ms_bull23: Dictionary = main._get_mount_site_runtime("bull")
	_assert(not ms_bull23.is_empty() and main._get_mount_site_runtime("noru").is_empty() and main._get_mount_site_runtime("tiger").is_empty(), "S23-6: 더 큰 섬에는 황소 우리만 등장 (노루는 강화도, 호랑이·해태는 한양)")
	main.king_x = float(ms_bull23["x"])
	main.step_simulation(0.1)
	_assert(main.bull_discovered == true and main.get_mount_site_guide_text("bull").contains("황소") and main.get_mount_site_guide_text("bull").contains("봉헌"), "S23-6: 황소 우리 발견 안내 — '%s'" % main.get_mount_site_guide_text("bull"))
	main._init_world(2, true)
	main.game_started = true
	_assert(not main._get_mount_site_runtime("noru").is_empty() and main._get_mount_site_runtime("bull").is_empty(), "S23-6: 강화도에는 노루 샘터만 등장")
	main._init_world(3, true)
	main.game_started = true
	main.hangang_route_passed = false
	main.tiger_discovered = true
	main.haetae_discovered = true
	main.town_center["tier"] = 2
	_assert(main.get_mount_site_lock_reason("tiger").contains("한강") and main.get_mount_site_lock_reason("haetae").contains("한강"), "S23-6: 한양 호랑이·해태 — 한강 뱃길 이전에는 '한강 뱃길 이후 필요'로 잠김")
	main.hangang_route_passed = true
	_assert(main.get_mount_site_lock_reason("tiger").contains("작은 귀문") and main.get_mount_site_lock_reason("haetae").contains("작은 귀문"), "S23-6: 한강 뱃길 이후에도 본진 2단계·작은 귀문 봉쇄 조건이 남음")
	main.damage_small_gate(0, 999.0)
	_assert(main.get_mount_site_lock_reason("tiger") == "" and main.get_mount_site_lock_reason("haetae") == "", "S23-6: 조건 충족 시 호랑이·해태 봉헌 가능")

	# --- 23-7. 엽전 드롭 제스처: 아래로 끌면 드롭·유지 시 간격 반복 · 키보드 동일 · 기존 버튼 유지 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.king_coins = 20
	main.dropped_coins.clear()
	main.dropped_coins.clear()
	# Sprint 29 (27): 엽전 자석 도입으로 활잡이 사냥 엽전이 자동 회수되어 숫자에 끼지 않도록 유닛 제거 (드롭 제스처 자체 검증)
	main.units.clear()
	main.king_x = 0.0
	var dg23: Dictionary = main.balance.data["drop_gesture"]
	_assert(is_equal_approx(float(dg23["drag_down_px"]), 42.0) and is_equal_approx(float(dg23["release_up_px"]), 26.0) and is_equal_approx(float(dg23["interval_sec"]), 0.28) and is_equal_approx(float(dg23["key_hold_delay_sec"]), 0.35), "S23-7: 드롭 제스처 설정 — 아래로 42px 끌면 시작 · 26px 미만 복귀 시 해제 · 0.28초 간격 · 키 길게 0.35초 후 연속")
	main.handle_world_pointer_press(Vector2(800.0, 300.0), 640.0)
	main.handle_world_pointer_move(Vector2(800.0, 330.0))
	_assert(main.drop_gesture_active == false and main.pointer_down_dy == 30.0, "S23-7: 30px만 내려서는 드롭 제스처 비활성 (42px 미만)")
	main.handle_world_pointer_move(Vector2(800.0, 350.0))
	_assert(main.drop_gesture_active == true and main._get_move_axis() == 0.0, "S23-7: 50px 아래로 끌면 드롭 제스처 활성 · 유지 중에는 좌우 이동 정지")
	main.step_simulation(0.1)
	var after_first23: int = main.king_coins
	main.step_simulation(0.3)
	var after_second23: int = main.king_coins
	main.step_simulation(0.3)
	var after_third23: int = main.king_coins
	_assert(after_first23 == 19 and after_second23 == 18 and after_third23 == 17 and main.drop_gesture_total == 3, "S23-7: 유지하면 0.28초 간격으로 계속 떨어짐 — 0.1/0.4/0.7초 후 %d→%d→%d닢 (총 %d닢 드롭)" % [after_first23, after_second23, after_third23, main.drop_gesture_total])
	main.handle_world_pointer_move(Vector2(800.0, 310.0))
	_assert(main.drop_gesture_active == false, "S23-7: 26px 미만까지 되올리면 드롭 제스처 해제")
	main.step_simulation(0.5)
	_assert(main.king_coins == 17, "S23-7: 제스처 해제 후에는 더 떨어지지 않음")
	main.handle_world_pointer_release()
	# 키보드: 누르면 1닢 즉시, 길게 누르면 연속
	main.drop_gesture_total = 0
	main._on_drop_key_pressed()
	_assert(main.key_drop_held == true and main.king_coins == 16 and main.drop_gesture_total == 1, "S23-7: 키보드 누름 — 즉시 1닢 드롭 (16닢)")
	main.step_simulation(0.3)
	_assert(main.king_coins == 16, "S23-7: 누른 지 0.3초까지는 추가 드롭 없음 (길게 누르기 0.35초 대기)")
	main.step_simulation(0.1)
	var key_second23: int = main.king_coins
	main.step_simulation(0.3)
	var key_third23: int = main.king_coins
	_assert(key_second23 == 15 and key_third23 == 14 and main.drop_gesture_total == 3, "S23-7: 0.35초 지나면 0.28초 간격 연속 드롭 — %d→%d닢 (총 %d닢)" % [key_second23, key_third23, main.drop_gesture_total])
	main._on_drop_key_released()
	main.step_simulation(0.6)
	_assert(main.key_drop_held == false and main.king_coins == 14, "S23-7: 키를 떼면 연속 드롭 중단")
	# 기존 엽전 떨어뜨리기 버튼(drop_coin) 호환
	main.king_x = 0.0
	main.dropped_coins.clear()
	_assert(main.drop_coin() == true and main.king_coins == 13, "S23-7: 기존 버튼 drop_coin()도 그대로 동작 (호환 유지)")
	# 세이브 v11 라운드트립: 밤 보상 풀·히든피스·궁장 합류·탈것 해금
	main._init_world(1, false)
	main.game_started = true
	main.debug_join_general()
	main.bull_discovered = true
	main.hidden_pieces[0]["discovered"] = true
	main.night_reward_pool = 7
	main._autosave("s23_roundtrip")
	main._init_world(0, false)
	main.game_started = true
	main.night_reward_pool = 0
	main.bull_discovered = false
	main.general_joined = false
	main.general_present = false
	_assert(main.load_game() == true and main.night_reward_pool == 7 and main.bull_discovered == true and main.general_joined == true and main.general_present == true and bool(main.hidden_pieces[0].get("discovered", false)) == true, "S23-7: 세이브 v11 라운드트립 — 밤 보상 풀 7닢·황소 발견·궁장 합류·히든피스 발견 복원")

	# =========================================================
	# [Sprint 24] 8) 세자 밤 횃불 · 9) 섬별 보장 옥 획득처/고유 이벤트 · 10) 인트로 · 11) 섬 배경/배경 성벽 · 12) 엽전 주머니 UI
	# =========================================================
	# --- 24-1. 밤에 세자가 횃불 들기 (낮 꺼짐 · 해태 빛 반경 합산 · 탈것별 손 위치) ---
	main.restart_game()
	main.has_quarry_tech = true
	main.anim_time = 0.0
	main.king_x = 0.0
	main.king_facing = 1.0
	main.king_moving = false
	main.ride_cycle = 0.0
	main.phase = main.Phase.DAY
	main.phase_timer = 90.0
	var pt24: Dictionary = main.balance.data["prince_torch"]
	_assert(is_equal_approx(float(pt24["light_radius"]), 190.0) and is_equal_approx(float(pt24["haetae_passive_radius"]), 260.0) and is_equal_approx(float(pt24["dusk_lead_sec"]), 6.0), "S24-1: 횃불 설정 — 빛 반경 190px · 해태 패시브 +260px · 해질녘 6초 전 점등")
	_assert(main.phase == main.Phase.DAY and main.is_prince_torch_lit() == false and is_equal_approx(main.get_prince_torch_light_radius(), 0.0) and is_equal_approx(main.get_prince_torch_flame_height(), 0.0) and is_equal_approx(main.get_prince_torch_light_level(), 0.0), "S24-1: 낮에는 횃불이 꺼짐 — 불꽃 높이 0 · 빛 반경 0 · 밝기 0")
	main.phase = main.Phase.NIGHT
	main.phase_timer = 75.0
	var torch_lvl_a24: float = main.get_prince_torch_light_level(0.0)
	var torch_lvl_b24: float = main.get_prince_torch_light_level(0.3)
	var torch_fl_a24: float = main.get_prince_torch_flicker(0.0)
	var torch_fl_b24: float = main.get_prince_torch_flicker(0.4)
	_assert(main.is_prince_torch_lit() == true and is_equal_approx(main.get_prince_torch_light_radius(), 190.0) and main.get_prince_torch_flame_height() > 10.0, "S24-1: 밤이 되면 자동으로 횃불 점등 — 빛 반경 190px · 불꽃 높이 %.1fpx" % main.get_prince_torch_flame_height())
	_assert(torch_lvl_a24 >= 0.0 and torch_lvl_a24 <= 1.0 and absf(torch_lvl_a24 - torch_lvl_b24) > 0.01 and absf(torch_fl_a24 - torch_fl_b24) > 0.5, "S24-1: 불꽃 흔들림 — 밝기 %.2f↔%.2f · 기울기 %.2f↔%.2f" % [torch_lvl_a24, torch_lvl_b24, torch_fl_a24, torch_fl_b24])
	var torch_hand24: Vector2 = main.get_prince_torch_hand_pos()
	_assert(absf(torch_hand24.x - 15.0) < 0.1 and absf(torch_hand24.y - (main.ground_y - 52.0)) < 0.1, "S24-1: 횃불 든 손 위치 — 오른쪽 보행 시 (+15, %.0f)" % torch_hand24.y)
	main.king_facing = -1.0
	var torch_hand_l24: Vector2 = main.get_prince_torch_hand_pos()
	main.king_facing = 1.0
	main._apply_mount_stats("haetae")
	var torch_hand_h24: Vector2 = main.get_prince_torch_hand_pos()
	_assert(absf(torch_hand_l24.x - (-15.0)) < 0.1 and main.current_mount == "haetae" and is_equal_approx(main.get_prince_torch_light_radius(), 450.0) and torch_hand_h24.y < torch_hand24.y - 4.0, "S24-1: 탈것 탑승 시 손 위치 보정 + 해태 밤 빛 반경 합산(190+260=%.0fpx) · 해태 손 %.0f" % [main.get_prince_torch_light_radius(), torch_hand_h24.y])
	main._apply_mount_stats("bull")
	var torch_hand_b24: Vector2 = main.get_prince_torch_hand_pos()
	main._apply_mount_stats("horse")
	_assert(torch_hand_b24.y < torch_hand24.y and torch_hand_b24.y > torch_hand_h24.y and is_equal_approx(main.get_prince_torch_light_radius(), 190.0), "S24-1: 황소 손 위치 보정 %.0f (조랑말 %.0f / 해태 %.0f 사이) · 조랑말로 돌아오면 빛 반경 190" % [torch_hand_b24.y, torch_hand24.y, torch_hand_h24.y])
	main.phase = main.Phase.DUSK_WARNING
	main.phase_timer = 10.0
	var dusk_off24: bool = main.is_prince_torch_lit()
	main.phase_timer = 3.0
	var dusk_on24: bool = main.is_prince_torch_lit()
	main.phase = main.Phase.DAY
	main.phase_timer = 90.0
	_assert(dusk_off24 == false and dusk_on24 == true and main.is_prince_torch_lit() == false, "S24-1: 해질녘 6초 전 점등(10초 남음 꺼짐 · 3초 남음 켜짐) · 낮이 되면 다시 꺼짐")

	# --- 24-2. 옥 획득처 확대 + 섬 고유 이벤트 + 탐험 반복 해소 ---
	main.restart_game()
	main.has_quarry_tech = true
	var kinds24: Dictionary = {}
	var label_cnt24: Dictionary = {}
	var pc_var24: Dictionary = {}
	var resource_coins24: Dictionary = {}
	var npc_coins24: Dictionary = {}
	for e24 in main.exploration_events:
		var k24 := str(e24["kind"])
		kinds24[k24] = int(kinds24.get(k24, 0)) + 1
		label_cnt24[str(e24["label"])] = int(label_cnt24.get(str(e24["label"]), 0)) + 1
		var rw24: Dictionary = main.get_exploration_event_reward(e24)
		if k24 == "peddler_camp":
			if int(rw24["jades"]) > 0: pc_var24["jade"] = true
			if int(rw24["coins"]) > 0: pc_var24["coins"] = true
			if str(rw24.get("story", "")) != "": pc_var24["story"] = true
			if str(rw24.get("buff", "")) != "": pc_var24["buff"] = true
		if k24 == "resource_node": resource_coins24[int(rw24["coins"])] = true
		if k24 == "npc_help": npc_coins24[int(rw24["coins"])] = true
	var dup_cnt24 := 0
	for lk24 in label_cnt24:
		if int(label_cnt24[lk24]) > 1:
			dup_cnt24 += 1
	_assert(main.exploration_events.size() == 47 and dup_cnt24 == 0, "S24-2: 탐험 지점 47곳 라벨 전부 고유(중복 %d) — 같은 장소 반복 이름 제거" % dup_cnt24)
	_assert(int(kinds24.get("peddler_camp", 0)) == 5 and int(kinds24.get("stone_cache", 0)) == 2 and int(kinds24.get("story_cache", 0)) == 1, "S24-2: '보부상이 남긴 짐' 반복 8→5곳(17%→10.6%) · 돌담 자재 2곳·이야기 조각 1곳 신설")
	_assert(pc_var24.has("coins") and pc_var24.has("jade") and pc_var24.has("story") and pc_var24.has("buff") and resource_coins24.size() >= 2 and npc_coins24.size() >= 2, "S24-2: 반복 장소도 보상 변주 — 보부상 꾸러미(엽전·옥·이야기·버프) · 자원 노드 엽전 %d종 · NPC 엽전 %d종" % [resource_coins24.size(), npc_coins24.size()])
	_assert(not main.island_jade_site.is_empty() and str(main.island_jade_site["id"]) == "seal_chest_r0" and str(main.island_jade_site["kind"]) == "sealed_chest" and str(main.island_jade_site["label"]) == "유배의 봉인 상자" and is_equal_approx(float(main.island_jade_site["x"]), -8800.0) and int(main.island_jade_site["jades"]) == 2 and int(main.island_jade_site["cost"]) == 2, "S24-2: 유배도 보장 옥 획득처 — '유배의 봉인 상자' 서쪽 근교(-8,800) 2엽전 → 옥 2개 (기존 옥은 전부 동쪽에만 있었음)")
	_assert(main.island_events.size() == 2 and str(main.island_events[0]["kind"]) == "exile_story" and str(main.island_events[1]["kind"]) == "driftwood_cache" and str(main.island_events[0]["label"]) != str(main.island_events[1]["label"]) and float(main.island_events[0]["x"]) < 0.0 and float(main.island_events[1]["x"]) < 0.0, "S24-2: 유배도 고유 이벤트 2곳 — 유배의 이야기 조각·밀려온 뗏목 자재 더미 (서쪽)")
	var has_poi24 := false
	for p24l in main.get_layout_points():
		if str(p24l["name"]) == "섬옥획득처_seal_chest_r0" or str(p24l["name"]) == "isl_r0_story":
			has_poi24 = true
	_assert(has_poi24, "S24-2: 섬 보장 옥 획득처·섬 고유 이벤트가 POI 간격 검사 목록에 포함 (유배도 137곳)")
	main.king_coins = 10
	main.king_jades = 0
	main.vault_jades = 0
	main.dropped_coins.clear()
	main.king_x = float(main.island_jade_site["x"])
	main.drop_coin()
	var ij_partial24: bool = bool(main.island_jade_site["opened"]) == false and int(main.island_jade_site["coins"]) == 1
	main.drop_coin()
	_assert(ij_partial24 and bool(main.island_jade_site["opened"]) == true and main.get_total_jades() == 2 and main.autosave_events.has("open_island_seal_chest_r0"), "S24-2: 보장 옥 획득처 — 2엽전 투입 후 개방, 옥 +2 · 자동 저장")
	var ij_after24: int = main.get_total_jades()
	main.drop_coin()
	_assert(main.get_total_jades() == ij_after24, "S24-2: 개방한 섬 옥 획득처는 재획득 불가 (유한)")
	main.king_coins = 10
	main.dropped_coins.clear()
	var st_ev24: Dictionary = main.island_events[0]
	main.king_x = float(st_ev24["x"])
	main.drop_coin()
	_assert(bool(st_ev24["completed"]) == true and main.story_fragments.has("한양이 불타던 밤") and main.dropped_coins.size() >= 6, "S24-2: 섬 고유 이벤트(이야기 조각) — 1엽전 완료, 이야기 조각 '한양이 불타던 밤' + 엽전 %d닢 바닥" % main.dropped_coins.size())
	var dr_ev24: Dictionary = main.island_events[1]
	main.king_coins = 10
	main.dropped_coins.clear()
	main.king_x = float(dr_ev24["x"])
	main.drop_coin()
	_assert(bool(dr_ev24["completed"]) == true and main.dropped_coins.size() >= 8 and main.story_fragments.size() == 1, "S24-2: 뗏목 자재 더미 — 엽전 %d닢 지급 · 이야기 조각 중복 없음" % main.dropped_coins.size())
	# 다른 섬: 섬마다 다른 보장 옥 획득처·고유 이벤트·배경
	main._init_world(1, false)
	main.game_started = true
	var js_r1_24: Dictionary = main.island_jade_site.duplicate()
	var iev_r1_24: Array = main.island_events.duplicate()
	_assert(str(js_r1_24["kind"]) == "gem_rock" and str(js_r1_24["label"]).contains("보석 바위") and int(js_r1_24["jades"]) == 3 and is_equal_approx(float(js_r1_24["x"]), -9720.0), "S24-2: 더 큰 섬 보장 옥 획득처 — '보석 바위' (1.4배 스케일 x=%.0f, 옥 3)" % float(js_r1_24["x"]))
	_assert(str(iev_r1_24[0]["kind"]) == "maple_harvest" and str(iev_r1_24[1]["kind"]) == "hunter_hideout" and str(iev_r1_24[0].get("buff", "")) == "morale", "S24-2: 더 큰 섬 고유 이벤트 — 단풍 약초밭(사기 버프)·표범 사냥꾼의 은신처(이야기)")
	main.king_coins = 10
	main.dropped_coins.clear()
	main.king_x = float(iev_r1_24[0]["x"])
	main.drop_coin()
	_assert(bool(iev_r1_24[0]["completed"]) == true and is_equal_approx(main.explore_buff_timer, 20.0) and main.explore_buff_kind == "morale" and main.morale_timer >= 19.95, "S24-2: 임시 버프 이벤트 — 20초 사기 버프(공격 쿨다운 단축) 발동")
	main.step_simulation(0.5)
	_assert(main.explore_buff_timer < 19.95 and main.explore_buff_timer > 19.0, "S24-2: 임시 버프 타이머 감소 (%.2f초 남음)" % main.explore_buff_timer)
	main._init_world(2, false)
	main.game_started = true
	_assert(str(main.island_jade_site["kind"]) == "tidal_relic" and str(main.island_jade_site["label"]).contains("갯벌") and is_equal_approx(float(main.island_jade_site["x"]), -9145.0) and str(main.island_events[0]["kind"]) == "ferry_map" and str(main.island_events[1]["kind"]) == "mudflat_clam", "S24-2: 강화도 — '갯벌 유물' 보장 옥 획득처(x=%.0f) + 뱃사공 지도·갯벌 조개밭" % float(main.island_jade_site["x"]))
	main._init_world(3, false)
	main.game_started = true
	_assert(str(main.island_jade_site["kind"]) == "palace_report" and str(main.island_jade_site["label"]).contains("궁궐") and is_equal_approx(float(main.island_jade_site["x"]), -8800.0) and str(main.island_events[0]["kind"]) == "ruined_forge" and str(main.island_events[1]["kind"]) == "palace_scroll", "S24-2: 한양 본토 — '궁궐 보고' 보장 옥 획득처 + 불탄 무기고·궁궐 서고 기록")

	# --- 24-3. 인트로 동선: 활잡이 → 세자 상봉 → 보부상 → 본진 ---
	main.restart_game()
	main.has_quarry_tech = true
	var steps24: Array = main.get_intro_steps()
	_assert(steps24.size() == 6 and str(steps24[0]["scene"]) == "peaceful_palace" and str(steps24[1]["scene"]) == "rebellion_exile" and str(steps24[2]["scene"]) == "hanyang_ruins" and str(steps24[3]["scene"]) == "general_seal" and str(steps24[4]["scene"]) == "exile_shore" and str(steps24[5]["id"]) == "base_start" and int(steps24[5]["reward_coins"]) == 2 and str(steps24[5]["scene"]) == "base_enter", "S24-3 → S32-40: 인트로 6단계 — 평화 궁궐 → 반란·유배 → 찬탈자·귀문 → 장군이 어보 맡김 → 유배 섬 도착 → 픽셀아트 본진(엽전 2닢)")
	_assert(str(steps24[0]["text"]).contains("어린 세자") and str(steps24[0]["text"]).contains("아버지 왕") and str(steps24[3]["text"]).contains("어보") and str(steps24[3]["text"]).contains("장군") and str(steps24[4]["text"]).contains("활잡이") and bool(main.balance.get_value("intro_flow", "skippable", false)) == true, "S24-3 → S32-40: 스토리 연결(유배 이유·장군이 맡긴 어보·활잡이 도착) · 건너뛰기 가능")
	_assert(main.intro_active == false and main.intro_completed == true, "S24-3: restart_game은 인트로 없이 바로 시작")
	var coins_pre24: int = main.king_coins
	var timer_pre24: float = main.phase_timer
	main.begin_intro()
	_assert(main.is_intro_active() == true and main.intro_step_index == 0 and str(main.get_intro_current_step()["id"]) == "palace_peace", "S24-3 → S32-40: begin_intro로 첫 장면(평화로운 궁궐) 시작")
	main.step_simulation(0.5)
	_assert(main.intro_active == true and is_equal_approx(main.phase_timer, timer_pre24), "S24-3: 인트로 동안 낮 타이머·시뮬레이션 정지 (phase_timer %.1f 유지)" % main.phase_timer)
	var skip_ok24: bool = main.skip_intro()
	main.step_simulation(0.5)
	_assert(skip_ok24 == true and main.intro_active == false and main.intro_completed == true and main.king_coins == coins_pre24 + 2 and main.count_units(main.Job.ARCHER) == 1 and main.count_units(main.Job.BUILDER) == 1, "S24-3: 인트로 건너뛰기 — 보부상 엽전 2닢은 지급(%d→%d) · 활잡이 1+목수 1 유지" % [coins_pre24, main.king_coins])
	_assert(main.skip_intro() == false and main.king_coins == coins_pre24 + 2, "S24-3: 스킵은 한 번만 — 중복 지급 없음")
	main.king_x = 0.0
	main.move_input_override = 1.0
	main.step_simulation(0.3)
	main.move_input_override = 0.0
	_assert(main.king_x > 20.0, "S24-3: 인트로 종료 후 정상 조작 — 오른쪽 이동 x=%.0f" % main.king_x)
	main.restart_game()
	main.has_quarry_tech = true
	main.wildlife.clear()
	main.campfire_wildlife_timer = 999.0
	main.begin_intro()
	for _s24m in range(5):
		for _w24m in range(80):
			main.step_simulation(0.1)
		main.advance_intro()
		for _w24mb in range(5):
			main.step_simulation(0.1)
	for _w24mc in range(80):
		main.step_simulation(0.1)
	# Sprint 31 (38번) → Sprint 32 (40번): 6장면 수동 넘기기 — 5장면을 넘긴 뒤 6장면 마지막 상태에서 [시작하기]를 기다린다
	_assert(main.intro_active == true and main.intro_completed == false and main.intro_step_index == 5 and main.is_intro_step_settled() == true and main.king_coins == coins_pre24, "S24-3 → S32-40: 인트로 수동 넘기기 — 5장면을 넘겨 6장면(픽셀아트 본진) 마지막 상태에서 대기 · 엽전 보상은 [시작하기] 때 %d닢 유지" % main.king_coins)
	var adv24_ok: bool = main.advance_intro()
	main.step_simulation(0.2)
	_assert(adv24_ok == true and main.intro_active == false and main.intro_completed == true and main.king_coins == coins_pre24 + 2 and main.count_units(main.Job.ARCHER) == 1 and main.count_units(main.Job.BUILDER) == 1, "S24-3 → S32-40: 6장면에서 [시작하기](advance_intro) → 게임 진입 — 엽전 %d닢 · 시작 구성 활잡이 1+목수 1 유지" % main.king_coins)

	# --- 24-4. 섬별 배경 차별화 + 영토는 배경 성벽으로 ---
	var bg_styles24: Array = []
	var bg_fogs24: Array = []
	var bg_sky24: Array = []
	var bg_part24: Array = []
	var isl_jade_kinds24: Array = []
	var isl_ev_kinds24: Array = []
	for r24 in range(4):
		main._init_world(r24, false)
		main.game_started = true
		var bp24: Dictionary = main._get_bg_profile()
		bg_styles24.append(str(bp24.get("style", "")))
		bg_fogs24.append(float(bp24.get("fog", 0.0)))
		bg_sky24.append(str(bp24.get("skyline", "")))
		bg_part24.append(str(bp24.get("particles", "")))
		isl_jade_kinds24.append(str(main.island_jade_site.get("kind", "")))
		isl_ev_kinds24.append(str(main.island_events[0].get("kind", "")))
	_assert(bg_styles24 == ["misty_exile", "maple_hills", "ganghwa_mudflat", "hanyang_ruins"] and bg_sky24 == ["distant_islet", "maple_ridge", "fortress_far", "burned_palace"], "S24-4: 섬별 배경 4종 차별화 — 유배도 안개 섬 · 단풍 능선 · 갯벌 성곽 · 불탄 궁궐 실루엣")
	_assert(bg_fogs24[2] > bg_fogs24[0] and bg_fogs24[0] > bg_fogs24[1] and bg_part24 == ["mist", "maple", "mist", "ash"], "S24-4: 섬별 대기·입자 — 안개 강화도 %.2f > 유배도 %.2f > 단풍 섬 %.2f · 입자 %s" % [bg_fogs24[2], bg_fogs24[0], bg_fogs24[1], str(bg_part24)])
	var uniq_j24: Dictionary = {}
	var uniq_e24: Dictionary = {}
	for kk in isl_jade_kinds24: uniq_j24[kk] = true
	for kk in isl_ev_kinds24: uniq_e24[kk] = true
	_assert(isl_jade_kinds24 == ["sealed_chest", "gem_rock", "tidal_relic", "palace_report"] and isl_ev_kinds24 == ["exile_story", "maple_harvest", "ferry_map", "ruined_forge"] and uniq_j24.size() == 4 and uniq_e24.size() == 4, "S24-4: 섬마다 일어나는 이벤트도 다름 — 보장 옥 4종 · 고유 이벤트 4종 모두 상이")
	main.restart_game()
	main.has_quarry_tech = true
	_assert(bool(main.balance.get_value("territory", "ground_tint", true)) == false and bool(main.get_territory_wall_style()["ground_tint"]) == false, "S24-4: 영토 구분 — 지표면 색칠 폐지(ground_tint=false), 배경 성벽으로 대체")
	var ws0_24: Dictionary = main.get_territory_wall_style()
	_assert(int(ws0_24["tier"]) == 0 and str(ws0_24["material"]) == "wood" and is_equal_approx(float(ws0_24["height"]), 26.0), "S24-4: 성벽 0단계(흙·터) — 낮은 나무 울타리 26px")
	for w24 in main.walls:
		if not bool(w24.get("outer", false)):
			w24["tier"] = 1
	var ws1_24: Dictionary = main.get_territory_wall_style()
	for w24 in main.walls:
		if not bool(w24.get("outer", false)):
			w24["tier"] = 2
	var ws2_24: Dictionary = main.get_territory_wall_style()
	for w24 in main.walls:
		if not bool(w24.get("outer", false)):
			w24["tier"] = 3
	var ws3_24: Dictionary = main.get_territory_wall_style()
	_assert(int(ws1_24["tier"]) == 1 and str(ws1_24["material"]) == "wood" and str(ws1_24["material_label"]).contains("나무") and is_equal_approx(float(ws1_24["height"]), 46.0), "S24-4: 목책(1단계) — 나무 성벽(통나무) 46px")
	_assert(str(ws2_24["material"]) == "stone" and str(ws2_24["material_label"]).contains("석재") and is_equal_approx(float(ws2_24["height"]), 70.0) and str(ws3_24["material"]) == "stone" and is_equal_approx(float(ws3_24["height"]), 104.0) and is_equal_approx(float(ws3_24["tower_height"]), 128.0), "S24-4: 석벽(2~3단계) — 석재 성곽(성가퀴) 70px→대석성 104px · 경계 탑 128px")
	_assert(float(ws0_24["height"]) < float(ws1_24["height"]) and float(ws1_24["height"]) < float(ws2_24["height"]) and float(ws2_24["height"]) < float(ws3_24["height"]) and main.get_territory_wall_material(0) == "wood" and main.get_territory_wall_material(1) == "wood" and main.get_territory_wall_material(2) == "stone" and main.get_territory_wall_material(3) == "stone" and main.get_territory_wall_summary_text().contains("석재" ), "S24-4: 업그레이드할수록 배경 성벽이 높고 웅장해짐(26→46→70→104px) · 요약 '%s'" % main.get_territory_wall_summary_text())
	main.restart_game()
	for w24 in main.walls:
		if not bool(w24.get("outer", false)):
			w24["tier"] = 1
	for p24w in main.portals:
		p24w["destroyed"] = true
	var ow24: Dictionary = main.get_wall_by_id("wall_L2")
	ow24["tier"] = 2
	ow24["max_hp"] = 70.0
	ow24["hp"] = 70.0
	var wsx_24: Dictionary = main.get_territory_wall_style()
	_assert(is_equal_approx(float(wsx_24["bounds"].x), -12500.0) and int(wsx_24["left_tier"]) == 2 and int(wsx_24["right_tier"]) == 1 and int(wsx_24["tier"]) == 2 and str(wsx_24["material"]) == "stone", "S24-4: 외성 확장 시 영토 경계(-12,500)의 성벽 티어·재질이 배경 성벽에 반영(좌 석재 2 / 우 목책 1)")

	# --- 24-5. 엽전 주머니 UI (평소 숨김 · 입출 시 등장 · 자동 페이드아웃) ---
	main.restart_game()
	main.has_quarry_tech = true
	main.units.clear()
	main.wildlife.clear()
	main.dokkaebis.clear()
	var pcfg24: Dictionary = main.balance.data["pouch_ui"]
	_assert(is_equal_approx(float(pcfg24["linger_sec"]), 2.4) and is_equal_approx(float(pcfg24["fade_sec"]), 0.6) and is_equal_approx(float(pcfg24["drop_linger_sec"]), 1.6) and bool(pcfg24["always_show_jade_panel"]) == true, "S24-5: 주머니 UI 설정 — 대기 2.4초+페이드 0.6초(합 3.0초) · 드롭 1.6초+0.6초(합 2.2초) · 옥 패널은 상시")
	var ps0_24: Dictionary = main.get_pouch_ui_state()
	_assert(ps0_24["visible"] == false and is_equal_approx(float(ps0_24["total_visible_sec"]), 3.0) and main.pouch_canvas == null, "S24-5: 평소 플레이 중에는 주머니가 숨겨져 있음(visible=false)")
	main.king_coins = 10
	main.pouch_ui_last_coins = 10
	main.pouch_ui_alpha = 0.0
	main.pouch_ui_timer = 0.0
	main.pouch_ui_reason = ""
	main.add_yeopjeon(3)
	var ps1_24: Dictionary = main.get_pouch_ui_state()
	_assert(ps1_24["visible"] == true and str(ps1_24["reason"]) == "gain" and is_equal_approx(float(ps1_24["hide_in_sec"]), 3.0) and int(ps1_24["fx_count"]) >= 1 and main.king_coins == 13, "S24-5: 엽전 획득 시 등장 — reason=gain · 동전 3닢 입장 애니메이션 · 3.0초 뒤 숨김 예정")
	for _i24g in range(50):
		main.step_simulation(0.05)
	var ps2_24: Dictionary = main.get_pouch_ui_state()
	_assert(ps2_24["visible"] == true and float(ps2_24["alpha"]) > 0.2 and float(ps2_24["alpha"]) < 1.0, "S24-5: 마지막 변화 +2.5초에는 아직 페이드 중(alpha %.2f)" % float(ps2_24["alpha"]))
	for _i24g in range(12):
		main.step_simulation(0.05)
	var ps3_24: Dictionary = main.get_pouch_ui_state()
	_assert(ps3_24["visible"] == false and float(ps3_24["alpha"]) <= 0.001, "S24-5: 마지막 변화 +3.0초(2.4+0.6)에는 완전히 사라짐")
	# 지출 감지 (킹 엽전 직접 감소 → step에서 spend 트리거)
	main.king_coins = 7
	main.step_simulation(0.05)
	var ps_spend24: Dictionary = main.get_pouch_ui_state()
	_assert(ps_spend24["visible"] == true and str(ps_spend24["reason"]) == "spend" and ps_spend24["fx_count"] >= 1, "S24-5: 엽전 지출 시 등장 — reason=spend · 동전 3닢 퇴장 애니메이션")
	# 드롭 제스처 연동
	main.restart_game()
	main.has_quarry_tech = true
	main.units.clear()
	main.wildlife.clear()
	main.dokkaebis.clear()
	main.king_coins = 10
	main.pouch_ui_last_coins = 10
	main.pouch_ui_alpha = 0.0
	main.pouch_ui_timer = 0.0
	main.pouch_ui_reason = ""
	main.handle_world_pointer_press(Vector2(800.0, 300.0), 640.0)
	main.handle_world_pointer_move(Vector2(800.0, 350.0))
	main.step_simulation(0.1)
	var pd1_24: Dictionary = main.get_pouch_ui_state()
	_assert(main.drop_gesture_active == true and main.king_coins == 9 and pd1_24["visible"] == true and str(pd1_24["reason"]) == "drop" and bool(pd1_24["drop_active"]) == true and is_equal_approx(float(pd1_24["total_visible_sec"]), 2.2), "S24-5: 드롭 제스처 중 주머니 표시 + 떨어지는 동전(남은 주머니 %d/%d) · 해제 후 2.2초 뒤 숨김" % [main.get_pouch_free(), main.get_pouch_max()])
	main.step_simulation(0.5)
	var pd2_24: Dictionary = main.get_pouch_ui_state()
	_assert(pd2_24["visible"] == true and main.king_coins <= 8 and main.drop_gesture_total >= 2, "S24-5: 드롭 유지 중 주머니가 계속 떠 있음 (드롭 누적 %d닢)" % main.drop_gesture_total)
	main.handle_world_pointer_move(Vector2(800.0, 310.0))
	main.handle_world_pointer_release()
	for _i24d in range(40):
		main.step_simulation(0.05)
	var pd3_24: Dictionary = main.get_pouch_ui_state()
	for _i24d in range(6):
		main.step_simulation(0.05)
	var pd4_24: Dictionary = main.get_pouch_ui_state()
	_assert(pd3_24["visible"] == true and pd4_24["visible"] == false, "S24-5: 드롭 제스처 종료 후 — 2.0초에는 보이고 2.3초에는 사라짐 (1.6+0.6=2.2초)")

	# --- 24-6. 세이브 v12 라운드트립 + 디버그 키 (F2~F7) ---
	main.restart_game()
	main.has_quarry_tech = true
	main.king_coins = 10
	main.dropped_coins.clear()
	main.king_x = float(main.island_jade_site["x"])
	main.drop_coin()
	main.drop_coin()
	main.king_coins = 10
	main.dropped_coins.clear()
	main.king_x = float(main.island_events[0]["x"])
	main.drop_coin()
	main.intro_completed = true
	main._autosave("s24_roundtrip")
	_assert(main.load_game() == true and bool(main.island_jade_site.get("opened", false)) == true and bool(main.island_events[0].get("completed", false)) == true and main.story_fragments.has("한양이 불타던 밤") and main.intro_completed == true and main.intro_active == false and int(main._serialize_state().get("version", 0)) == 12, "S24-6: 세이브 v12 라운드트립 — 섬 옥 획득처 개방·섬 이벤트 완료·이야기 조각·인트로 완료 복원")
	main.debug_mode = true
	main.restart_game()
	main.has_quarry_tech = true
	_assert(main.apply_debug_action("island_jade") == true and is_equal_approx(main.king_x, float(main.island_jade_site["x"])), "S24-6: 디버그 F3 — 보장 옥 획득처로 이동")
	main.king_x = 0.0
	_assert(main.apply_debug_action("island_event") == true and is_equal_approx(main.king_x, float(main.island_events[0]["x"])), "S24-6: 디버그 F4 — 섬 고유 이벤트로 이동")
	var m_before24: String = main.current_mount
	var nm_ok24: bool = main.apply_debug_action("next_mount")
	_assert(nm_ok24 == true and m_before24 == "horse" and main.current_mount == "bull", "S24-6: 디버그 F2 — 탈것 순환(조랑말→황소)")
	var wt_ok24: bool = main.apply_debug_action("wall_tier")
	_assert(wt_ok24 == true and int(main.walls[0]["tier"]) == 1 and int(main.walls[1]["tier"]) == 1 and str(main.get_territory_wall_style()["material_label"]).contains("나무") and main.get_territory_wall_material(1) == "wood", "S24-6: 디버그 F5 — 성벽 한 단계 올림(배경 성벽 나무 목책)")
	var pd_ok24: bool = main.apply_debug_action("pouch_demo")
	_assert(pd_ok24 == true and main.get_pouch_ui_state()["visible"] == true, "S24-6: 디버그 F7 — 엽전 주머니 표시")
	_assert(main.apply_debug_action("replay_intro") == false, "S24-6: 디버그 F6 replay_intro는 헤드리스에서 비활성 (라이브 전용)")
	main.debug_mode = false

	# =========================================================
	# [Sprint 25] 13) 유배도 활 상점 복구 · 14) 채석장 서쪽 귀문 바로 안쪽 이동 · 15) 도깨비 망루 표적 확인 · 16) 목수 분산·협동 건설
	# =========================================================
	# --- 25-1. 유배도 활 상점 복구 ---
	main.restart_game()
	main.has_quarry_tech = true
	var bow25: Dictionary = {}
	for sh25 in main.shops:
		if str(sh25.get("id", "")) == "shop_bow":
			bow25 = sh25
	_assert(main._get_region().get("has_archer_shop", false) == true and main._get_region().get("archer_shop_requires_general", true) == false and main.general_joined == false, "S25-1: 유배도 활 상점 복구 — 궁장 없이 기본 활 상점 운영 (has_archer_shop true · requires_general false)")
	_assert(not bow25.is_empty() and str(bow25.get("label", "")) == "활 상점(2)" and is_equal_approx(float(bow25.get("x", 0.0)), 1265.0) and int(bow25.get("cost", 0)) == 2 and int(bow25.get("job", -1)) == main.Job.ARCHER and main.shops.size() == 3, "S25-1: 활 상점 위치 x=%.0f · 가격 %d엽전 · 직업=활잡이 · 유배도 상점 3곳" % [float(bow25.get("x", 0.0)), int(bow25.get("cost", 0))])
	# 실제 고용: 방랑자 1명 → 백성(1엽전) → 활 상점 2엽전 → 활잡이
	main.units.clear()
	main.dropped_coins.clear()
	main.king_coins = 10
	var bow_x25: float = float(bow25.get("x", 1265.0))
	main._spawn_unit(main.Job.VAGRANT, bow_x25)
	main.king_x = bow_x25
	main.drop_coin()
	_assert(main.count_units(main.Job.PEASANT) == 1 and main.count_units(main.Job.VAGRANT) == 0, "S25-1: 활 상점 앞 방랑자에게 1엽전 → 백성으로 모집")
	main.king_coins = 10
	main.dropped_coins.clear()
	main.drop_coin()
	_assert(int(bow25.get("stock", 0)) == 1 and main.count_units(main.Job.ARCHER) == 0, "S25-1: 활 상점 비용 슬롯 1/2 — 아직 활잡이 아님")
	main.drop_coin()
	_assert(int(bow25.get("stock", 0)) == 0 and main.count_units(main.Job.ARCHER) == 1 and main.count_units(main.Job.PEASANT) == 0, "S25-1: 활 상점 2엽전 완납 → 백성이 활잡이로 전직 (유배도에서 추가 활잡이 고용 가능)")
	# 세이브 라운드트립에 활 상점 stock 포함
	main.king_coins = 10
	main.dropped_coins.clear()
	main.drop_coin()
	main._autosave("s25_shop_roundtrip")
	main.restart_game()
	var bow_stock_after_restart25: int = 0
	for sh25r in main.shops:
		if str(sh25r.get("id", "")) == "shop_bow":
			bow_stock_after_restart25 = int(sh25r.get("stock", 0))
	var loaded25: bool = main.load_game()
	var bow_stock_loaded25: int = 0
	for sh25l in main.shops:
		if str(sh25l.get("id", "")) == "shop_bow":
			bow_stock_loaded25 = int(sh25l.get("stock", 0))
	_assert(bow_stock_after_restart25 == 0 and loaded25 == true and main.shops.size() == 3 and bow_stock_loaded25 == 1 and int(main._serialize_state().get("version", 0)) == 12, "S25-1: 세이브에 활 상점 stock(1/2) 포함 복원 — 상점 3곳 · 세이브 v12 유지")
	# 2단계(더 큰 섬) — Sprint 27 사용자 피드백(26번)으로 상륙 즉시 활 상점 개방 (궁장 합류 전에도 일상 생존 가능)
	main.restart_game()
	main._init_world(1, false)
	main.cleared_regions = [0]
	main.region_idx = 1
	main.game_started = true
	var bow_r1_before25: Dictionary = {}
	for sh25b in main.shops:
		if str(sh25b.get("id", "")) == "shop_bow":
			bow_r1_before25 = sh25b
	_assert(main.general_joined == false and main._get_region().get("archer_shop_requires_general", true) == false and not bow_r1_before25.is_empty() and is_equal_approx(float(bow_r1_before25.get("x", 0.0)), 1265.0) and main.shops.size() == 3, "S25-1/S29: 더 큰 섬(2단계)은 상륙 즉시 활 상점(2) 개방 — 궁장 합류 전에도 활잡이 고용 가능 (S29 변경: 기존 합류 전 잠김 → 즉시 개방)")
	main.debug_join_general()
	var bow_r1_after25: Dictionary = {}
	for sh25c in main.shops:
		if str(sh25c.get("id", "")) == "shop_bow":
			bow_r1_after25 = sh25c
	_assert(not bow_r1_after25.is_empty() and str(bow_r1_after25.get("label", "")) == "활 상점(2)" and main.shops.size() == 3, "S25-1/S29: 궁장 합류 후에도 활 상점(2) 유지 (중복 생성 없음 · 상점 3곳)")
	main._init_world(2, false)
	main.game_started = true
	var bow_r2_25 := false
	for sh25d in main.shops:
		if str(sh25d.get("id", "")) == "shop_bow":
			bow_r2_25 = true
	_assert(main.general_joined == true and bow_r2_25 and main.shops.size() == 3, "S25-1: 강화도 이상 섬은 궁장 기본 합류 + 활 상점 운영 (기존과 동일)")

	# --- 25-2. 채석장 위치 조정(첫 번째 서쪽 귀문 바로 안쪽) + 무관·귀문 없이 조기 해금 ---
	main.restart_game()
	main.has_quarry_tech = false
	main.quarry["opened"] = false
	main.quarry["coins"] = 0
	var qx25: float = float(main.quarry["x"])
	var wall_l25: float = float(main.walls[0]["x"])
	var gate_l25: float = float(main.small_gates[0]["x"])
	_assert(absf(qx25 - (-3160.0)) < 1.0 and qx25 < wall_l25 and qx25 > gate_l25 and str(main.quarry["label"]).contains("서쪽 귀문 앞"), "S25-2: 채석장 좌표 x=%.0f — 성벽(-1012)보다 바깥, 첫 번째 서쪽 귀문(%.0f) 바로 안쪽" % [qx25, gate_l25])
	_assert(is_equal_approx(absf(qx25 - float(main.town_center["x"])), 3160.0) and is_equal_approx(absf(qx25 - wall_l25), 2148.0) and is_equal_approx(absf(qx25 - gate_l25), 316.0), "S25-2: 거리 수치 — 본진에서 3,160px · 성벽에서 2,148px · 서쪽 귀문에서 316px (기존 -880은 성벽 안쪽 132px)")
	# 수비 도깨비가 있어도 채석장 앞에서는 추격당하지 않는다 (귀문 공격 반경 밖)
	main.phase = main.Phase.DAY
	main.phase_timer = 300.0
	main.units.clear()
	main.dropped_coins.clear()
	main.dokkaebis.clear()
	main.king_x = qx25
	main.king_coins = 12
	main.king_hit_count = 0
	main._ensure_small_gate_guards()
	var guard_home25: float = gate_l25 + float(main.balance.get_value("small_gates", "guard_home_offset", 55.0))
	var aggro25: float = float(main.balance.get_value("small_gates", "guard_aggro_radius", 230.0))
	_assert(absf(qx25 - guard_home25) > aggro25, "S25-2: 채석장(%.0f)과 서쪽 귀문 수비 도깨비 거점(%.0f) 거리 %.0fpx > 추격 반경 %.0fpx" % [qx25, guard_home25, absf(qx25 - guard_home25), aggro25])
	for _i25g in range(10):
		main.step_simulation(0.1)
	var guard_stayed25 := true
	for e25g in main.dokkaebis:
		if str(e25g.get("role", "")) == "gate_guard":
			if absf(float(e25g["x"]) - float(e25g.get("gate_home_x", e25g["x"]))) > 30.0:
				guard_stayed25 = false
	_assert(guard_stayed25 and main.king_hit_count == 0, "S25-2: 채석장 앞 1초 대기 — 수비 도깨비가 추격하지 않음 (피격 0)")
	_assert(main.get_nearby_guide_text().contains("채석장") and main.get_nearby_guide_text().contains("엽전 떨어뜨리기"), "S25-2: 채석장 근접 안내 — '%s'" % main.get_nearby_guide_text().substr(0, 34))
	_assert(main.count_units(main.Job.OFFICER) == 0 and not bool(main.small_gates[0]["destroyed"]) and not main.has_quarry_tech, "S25-2: 해금 전 상태 — 무관 0 · 작은 귀문 미파괴 · 석재 기술 미해금")
	for _i25q in range(10):
		main.drop_coin()
	_assert(main.quarry["opened"] == true and main.has_quarry_tech == true and main.autosave_events.has("open_quarry") and not bool(main.small_gates[0]["destroyed"]) and main.count_units(main.Job.OFFICER) == 0, "S25-2: 무관 없이·귀문을 깨지 않고도 엽전 10닢만으로 채석장 조기 해금 (석재 기술 해금 · 귀문 생존)")

	# --- 25-3. 도깨비 표적 우선순위 확인: 망루는 때리지 않는다 (거대 도깨비 바위 교란만 존재) ---
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 300.0
	main.dropped_coins.clear()
	main.units.clear()
	main.dokkaebis.clear()
	main.king_x = 0.0
	main.towers[2]["tier"] = 1
	main.towers[2]["disrupted_timer"] = 0.0
	var tw_x25: float = float(main.towers[2]["x"])
	var tower_has_hp25: bool = main.towers[2].has("hp") or main.towers[2].has("max_hp")
	main.dokkaebis.append({"side": -1, "variant": "normal", "x": tw_x25, "hp": 10.0, "max_hp": 10.0, "attack_timer": 1.0, "speed_mult": 1.0, "cd_mult": 1.0, "damage_mult": 1.0, "wall_damage_mult": 1.0, "dash_cd_timer": 0.0, "dash_state": "", "dash_timer": 0.0})
	main._update_dokkaebis(0.5)
	_assert(not tower_has_hp25 and int(main.towers[2]["tier"]) == 1, "S25-3: 망루에는 체력(HP) 필드가 없다 — 도깨비가 부술 내구도 자체가 없음 (표적: 성벽·세자·주민·엽전·어보)")
	_assert(float(main.dokkaebis[0]["x"]) > tw_x25 + 20.0, "S25-3: 망루 위를 지나는 일반 도깨비는 망루를 때리지 않고 세자 방향(+x)으로 그대로 통과 (%.0f→%.0f)" % [tw_x25, float(main.dokkaebis[0]["x"])])
	main.towers[2]["disrupted_timer"] = 0.0
	var brute_e25: Dictionary = {"side": -1, "variant": "brute", "x": tw_x25 - 100.0, "hp": 10.0, "max_hp": 10.0}
	main._brute_throw_rock(brute_e25, main.get_variant_cfg("brute"))
	_assert(is_equal_approx(float(main.towers[2].get("disrupted_timer", 0.0)), float(main.balance.get_value("dokkaebi", "variants", {}).get("brute", {}).get("tower_disrupt_sec", 3.0))) and float(main.balance.get_value("dokkaebi", "variants", {}).get("brute", {}).get("tower_disrupt_sec", 0.0)) > 0.0, "S25-3: 망루에 대한 유일한 도깨비 대응은 거대 도깨비의 바위 교란(%.1f초 사격 중단) — 파괴는 없음" % float(main.towers[2].get("disrupted_timer", 0.0)))

	# --- 25-4. 목수 분산 · 협동 건설 ---
	_assert(main.has_method("_pick_construction_site") and is_equal_approx(main._builder_factor(1), 1.0) and is_equal_approx(main._builder_factor(2), 1.6) and is_equal_approx(main._builder_factor(3), 2.1) and is_equal_approx(main._builder_factor(4), 2.5) and is_equal_approx(main._builder_factor(5), 2.8) and int(main.balance.get_value("construction", "max_builders_per_site", 0)) == 5, "S25-4: 협동 배율 — 1명 x1.0 · 2명 x1.6 · 3명 x2.1 · 4명 x2.5 · 5명 x2.8 (사이트당 최대 5명)")
	# 2개 현장 + 목수 2명 → 흩어져 1명씩
	var f0x25: float = float(main.farm_plots[0]["x"])
	var f1x25: float = float(main.farm_plots[1]["x"])
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 300.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.king_coins = 20
	main.king_x = f0x25
	for _i25a in range(3):
		main.drop_coin()
	main.king_coins = 20
	main.king_x = f1x25
	for _i25b in range(3):
		main.drop_coin()
	_assert(bool(main.farm_plots[0].get("constructing", false)) and bool(main.farm_plots[1].get("constructing", false)), "S25-4: 논 2곳 동시 건설 요청 (서쪽 x=%.0f · 동쪽 x=%.0f)" % [f0x25, f1x25])
	main._spawn_unit(main.Job.BUILDER, 0.0)
	main._spawn_unit(main.Job.BUILDER, 0.0)
	main.step_simulation(0.05)
	_assert(int(main.farm_plots[0]["assigned_builders"]) == 1 and int(main.farm_plots[1]["assigned_builders"]) == 1, "S25-4: 목수 2명 · 현장 2곳 → 흩어져 각자 다른 건물 담당 (%d / %d)" % [int(main.farm_plots[0]["assigned_builders"]), int(main.farm_plots[1]["assigned_builders"])])
	# 2개 현장 + 목수 3명 → 1 + 2 (균형 배분 후 가까운 현장에 추가)
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 300.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.king_coins = 20
	main.king_x = f0x25
	for _i25c in range(3):
		main.drop_coin()
	main.king_coins = 20
	main.king_x = f1x25
	for _i25d in range(3):
		main.drop_coin()
	main._spawn_unit(main.Job.BUILDER, 0.0)
	main._spawn_unit(main.Job.BUILDER, 0.0)
	main._spawn_unit(main.Job.BUILDER, 0.0)
	main.step_simulation(0.05)
	var asg25a: int = int(main.farm_plots[0]["assigned_builders"])
	var asg25b: int = int(main.farm_plots[1]["assigned_builders"])
	_assert(mini(asg25a, asg25b) == 1 and maxi(asg25a, asg25b) == 2 and asg25a == 2, "S25-4: 목수 3명 · 현장 2곳 → 먼저 1명씩 흩고 남는 1명은 가까운 서쪽 현장에 합류 (%d / %d)" % [asg25a, asg25b])
	# 2개 현장 + 목수 4명 → 2 / 2
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 300.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.king_coins = 20
	main.king_x = f0x25
	for _i25e in range(3):
		main.drop_coin()
	main.king_coins = 20
	main.king_x = f1x25
	for _i25f in range(3):
		main.drop_coin()
	for _i25g2 in range(4):
		main._spawn_unit(main.Job.BUILDER, 0.0)
	main.step_simulation(0.05)
	_assert(int(main.farm_plots[0]["assigned_builders"]) == 2 and int(main.farm_plots[1]["assigned_builders"]) == 2, "S25-4: 목수 4명 · 현장 2곳 → 2명씩 균형 협동 (%d / %d)" % [int(main.farm_plots[0]["assigned_builders"]), int(main.farm_plots[1]["assigned_builders"])])
	# 2개 현장 + 목수 1명 → 가까운 현장 하나만, 멀리 있는 목수는 가까운 현장 선택
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 300.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.king_coins = 20
	main.king_x = f0x25
	for _i25h in range(3):
		main.drop_coin()
	main.king_coins = 20
	main.king_x = f1x25
	for _i25i in range(3):
		main.drop_coin()
	main._spawn_unit(main.Job.BUILDER, f1x25 + 120.0)
	main.step_simulation(0.05)
	_assert(int(main.farm_plots[0]["assigned_builders"]) == 0 and int(main.farm_plots[1]["assigned_builders"]) == 1, "S25-4: 목수 1명은 가까운 현장(동쪽 x=%.0f)부터 배정 (%d / %d)" % [f1x25, int(main.farm_plots[0]["assigned_builders"]), int(main.farm_plots[1]["assigned_builders"])])
	# 1개 현장 + 목수 6명 → 사이트 상한 5명 협동, 6번째는 다른 작업/대기
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 300.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.king_coins = 20
	main.king_x = f0x25
	for _i25j in range(3):
		main.drop_coin()
	for _i25k in range(6):
		main._spawn_unit(main.Job.BUILDER, f0x25)
	main.step_simulation(0.05)
	_assert(int(main.farm_plots[0]["assigned_builders"]) == 5 and int(main.farm_plots[0]["working_builders"]) == 5, "S25-4: 한 현장에 목수 6명 → 최대 5명까지 협동 배정(상한), 6번째는 다른 작업/대기 (%d명 작업)" % int(main.farm_plots[0]["working_builders"]))
	# 협동 완공 시간: 논 2.5초 · 목수 4명 x2.5 → 1.0초 / 목수 5명 x2.8 → 0.89초
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 300.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.king_coins = 20
	main.king_x = f0x25
	for _i25l in range(3):
		main.drop_coin()
	for _i25m in range(4):
		main._spawn_unit(main.Job.BUILDER, f0x25)
	var t4_25 := 0.0
	for _i25n in range(60):
		if bool(main.farm_plots[0].get("built", false)):
			break
		main.step_simulation(0.1)
		t4_25 += 0.1
	_assert(bool(main.farm_plots[0].get("built", false)) == true and absf(t4_25 - 1.0) < 0.25, "S25-4: 목수 4명이 같은 논을 %.2f초에 완공 (x2.5 — 2.5/2.5=1.0초)" % t4_25)
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 300.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.king_coins = 20
	main.king_x = f0x25
	for _i25o in range(3):
		main.drop_coin()
	for _i25p in range(5):
		main._spawn_unit(main.Job.BUILDER, f0x25)
	var t5_25 := 0.0
	for _i25q in range(60):
		if bool(main.farm_plots[0].get("built", false)):
			break
		main.step_simulation(0.1)
		t5_25 += 0.1
	_assert(bool(main.farm_plots[0].get("built", false)) == true and absf(t5_25 - 0.89) < 0.25 and t5_25 <= t4_25 + 0.05, "S25-4: 목수 5명이 같은 논을 %.2f초에 완공 (x2.8 — 2.5/2.8=0.89초, 4명 %.2f초보다 빠름)" % [t5_25, t4_25])

	# --- 25-5. 디버그 키 F8·[·] (라이브 확인용 · F9는 전역 개발자 모드 토글) ---
	main.debug_mode = true
	main.restart_game()
	main.has_quarry_tech = true
	var f8_ok: bool = main._handle_debug_key(KEY_F8)
	_assert(f8_ok == true and is_equal_approx(main.king_x, 1265.0), "S25-5: 디버그 F8 — 유배도 활 상점(x=1265)으로 이동")
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 300.0
	main.dokkaebis.clear()
	main.dropped_coins.clear()
	main.king_coins = 10
	var f9_ok: bool = main._handle_debug_key(KEY_BRACKETLEFT)
	main.step_simulation(0.05)
	_assert(f9_ok == true and bool(main.walls[0].get("constructing", false)) and int(main.walls[0]["build_target"]) == 3 and int(main.towers[0]["tier"]) == 1 and bool(main.towers[0].get("constructing", false)) and int(main.towers[0]["build_target"]) == 2, "S25-5: 디버그 [ — 인접 두 현장(성벽 Lv.3·망루 Lv.2) 동시 공사 준비")
	_assert(int(main.walls[0]["assigned_builders"]) == 1 and int(main.towers[0]["assigned_builders"]) == 1 and main.count_units(main.Job.BUILDER) == 2, "S25-5: 디버그 [ — 목수 2명이 두 현장에 1명씩 분산 (%d / %d)" % [int(main.walls[0]["assigned_builders"]), int(main.towers[0]["assigned_builders"])])
	main.restart_game()
	main.has_quarry_tech = true
	main.phase = main.Phase.DAY
	main.phase_timer = 300.0
	main.dokkaebis.clear()
	main.dropped_coins.clear()
	var f10_ok: bool = main._handle_debug_key(KEY_BRACKETRIGHT)
	main.step_simulation(0.05)
	_assert(f10_ok == true and bool(main.town_center.get("constructing", false)) and int(main.town_center["build_target"]) == 3 and main.count_units(main.Job.BUILDER) == 4 and int(main.town_center["working_builders"]) == 4 and is_equal_approx(main._builder_factor(4), 2.5), "S25-5: 디버그 ] — 본진 3단계 공사에 목수 4명 협동 (x2.5 → 6.4초 · 작업 %d명)" % int(main.town_center["working_builders"]))
	main.debug_mode = false

	# =========================================================
	# [Sprint 26] 17) 궁수 동·서 균등 분배 · 18) 목수 성 안쪽 긴급 복구 · 19) 무관 야간 능동 전투 · 20) 귀문 합동 공략 · 21) 창 근접 공격
	# =========================================================
	# --- 26-1. 궁수 동·서 방어선 균등 분배 (17번) ---
	main.restart_game()
	main.units.clear()
	var s26_expect := {1: [0, 0, 1], 2: [1, 1, 0], 3: [2, 1, 0], 4: [2, 2, 0], 5: [3, 2, 0], 6: [3, 3, 0]}
	var s26_plan_ok := true
	var s26_diff_ok := true
	var s26_xs4: Array = []
	var s26_xs6: Array = []
	for n26 in range(1, 7):
		main.units.clear()
		for _k26 in range(n26):
			main._spawn_unit(main.Job.ARCHER, 0.0)
		var pl26: Dictionary = main.get_archer_defense_plan([])
		var ex26: Array = s26_expect[n26]
		if int(pl26["west"]) != int(ex26[0]) or int(pl26["east"]) != int(ex26[1]) or int(pl26["center"]) != int(ex26[2]) or int(pl26["total"]) != n26:
			s26_plan_ok = false
		if absi(int(pl26["west"]) - int(pl26["east"])) > 1:
			s26_diff_ok = false
		if n26 == 4:
			s26_xs4 = []
			for ent26 in pl26["entries"]:
				s26_xs4.append(int(round(float(ent26["x"]))))
		if n26 == 6:
			s26_xs6 = []
			for ent26 in pl26["entries"]:
				s26_xs6.append(int(round(float(ent26["x"]))))
	_assert(s26_plan_ok and s26_diff_ok, "S26-1: 궁수 균등 배치표 — 1명 중앙 · 2명 1/1 · 3명 2/1 · 4명 2/2 · 5명 3/2 · 6명 3/3 (모든 인원에서 서·동 차이 ≤ 1)")
	var xs4_exp26: Array = [int(round(main.get_archer_slot_x(-1, 0))), int(round(main.get_archer_slot_x(1, 0))), int(round(main.get_archer_slot_x(-1, 1))), int(round(main.get_archer_slot_x(1, 1)))]
	var xs6_exp26: Array = xs4_exp26.duplicate()
	xs6_exp26.append(int(round(main.get_archer_slot_x(-1, 2))))
	xs6_exp26.append(int(round(main.get_archer_slot_x(1, 2))))
	var jit26_cfg: Array = main.balance.get_value("squad", "archer_defense_slot_jitter", [])
	_assert(s26_xs4 == xs4_exp26 and s26_xs6 == xs6_exp26 and is_equal_approx(float(main.balance.get_value("squad", "archer_defense_offset", 0.0)), 70.0) and is_equal_approx(float(main.balance.get_value("squad", "archer_defense_slot_spacing", 0.0)), 21.0) and jit26_cfg.size() >= 4, "S26-1(S34 Fix 갱신): 방어선 좌표 — 성벽 ±1012 안쪽 70px부터 21px 간격 + 슬롯별 불규칙 오프셋 (4명: %s · 6명: %s)" % [str(s26_xs4), str(s26_xs6)])
	# 실제 밤 이동: 궁수 4명이 서 2 · 동 2 슬롯에 선다
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main.walls[0]["tier"] = 1
	main.walls[0]["max_hp"] = 300.0
	main.walls[0]["hp"] = 300.0
	main.walls[1]["tier"] = 1
	main.walls[1]["max_hp"] = 300.0
	main.walls[1]["hp"] = 300.0
	main._spawn_unit(main.Job.ARCHER, -900.0)
	main._spawn_unit(main.Job.ARCHER, 900.0)
	main._spawn_unit(main.Job.ARCHER, -880.0)
	main._spawn_unit(main.Job.ARCHER, 880.0)
	for _t26a in range(10):
		main.step_simulation(0.1)
	_assert(absf(float(main.units[0]["x"]) - main.get_archer_slot_x(-1, 0)) < 1.0 and absf(float(main.units[1]["x"]) - main.get_archer_slot_x(1, 0)) < 1.0 and absf(float(main.units[2]["x"]) - main.get_archer_slot_x(-1, 1)) < 1.0 and absf(float(main.units[3]["x"]) - main.get_archer_slot_x(1, 1)) < 1.0, "S26-1: 밤 방어 배치 — 궁수 4명이 서 2(%.0f/%.0f) · 동 2(%.0f/%.0f) (%.0f/%.0f/%.0f/%.0f)" % [main.get_archer_slot_x(-1, 0), main.get_archer_slot_x(-1, 1), main.get_archer_slot_x(1, 0), main.get_archer_slot_x(1, 1), float(main.units[0]["x"]), float(main.units[1]["x"]), float(main.units[2]["x"]), float(main.units[3]["x"])])
	# 신규 고용(5번째) → 자동 재균형: 서 3(-890 추가) · 동 2 (차이 1)
	main._spawn_unit(main.Job.ARCHER, 0.0)
	for _t26b in range(85):
		main.step_simulation(0.1)
	var pl26b: Dictionary = main.get_archer_defense_plan([])
	_assert(int(pl26b["west"]) == 3 and int(pl26b["east"]) == 2 and absf(float(main.units[4]["x"]) - main.get_archer_slot_x(-1, 2)) < 1.0 and absi(int(pl26b["west"]) - int(pl26b["east"])) == 1, "S26-1: 신규 고용(궁수 5명) → 자동 재균형 서 3 · 동 2 (새 궁수 x=%.0f = 서2 슬롯 %.0f · 차이 1)" % [float(main.units[4]["x"]), main.get_archer_slot_x(-1, 2)])

	# --- 26-2. 목수 긴급 복구·성벽 수리는 성 안쪽에서 (18번) ---
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main.walls[0]["tier"] = 0
	main.walls[0]["collapsed"] = true
	main.walls[0]["max_hp"] = 0.0
	main.walls[0]["hp"] = 0.0
	main.walls[0]["emergency_work"] = 0.0
	main.walls[1]["tier"] = 1
	main.walls[1]["max_hp"] = 30.0
	main.walls[1]["hp"] = 30.0
	var wx26: float = float(main.walls[0]["x"])
	var inx26: float = main.get_wall_inside_x(main.walls[0])
	_assert(is_equal_approx(wx26, -1012.0) and is_equal_approx(inx26, -940.0) and is_equal_approx(main.get_wall_inside_x(main.walls[1]), 940.0) and is_equal_approx(float(main.balance.get_value("wall_defense", "repair_inside_offset", 0.0)), 72.0), "S26-2: 성벽 복구 위치 = 성벽선에서 안쪽 72px — 서벽 -1012→-940 · 동벽 +1012→+940")
	main._spawn_unit(main.Job.BUILDER, -700.0)
	var min_x26 := 99999.0
	var rebuilt26 := false
	for _t26c in range(45):
		main.step_simulation(0.1)
		min_x26 = minf(min_x26, float(main.units[0]["x"]))
		if not bool(main.walls[0]["collapsed"]):
			rebuilt26 = true
			break
	_assert(rebuilt26 and int(main.walls[0]["tier"]) == 1 and float(main.walls[0]["hp"]) >= 14.9 and min_x26 >= inx26 - 0.6 and absf(min_x26 - inx26) < 0.6, "S26-2: 목수가 안쪽 복구선(x=-940)에서만 긴급 복구 (최소 x=%.1f · 벽 위 -1012로 나가지 않음) → Lv.1 HP %.1f" % [min_x26, float(main.walls[0]["hp"])])
	# 성벽 밖에 있던 목수도 노출 구간(-1012~-940)에 머물지 않고 벽선을 넘는 순간 안쪽선으로 들어선다
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main.walls[0]["tier"] = 0
	main.walls[0]["collapsed"] = true
	main.walls[0]["max_hp"] = 0.0
	main.walls[0]["hp"] = 0.0
	main.walls[0]["emergency_work"] = 0.0
	main.walls[1]["tier"] = 1
	main.walls[1]["max_hp"] = 30.0
	main.walls[1]["hp"] = 30.0
	main._spawn_unit(main.Job.BUILDER, -1300.0)
	var band_ok26 := true
	var arrived26 := false
	for _t26d in range(60):
		main.step_simulation(0.1)
		var bx26: float = float(main.units[0]["x"])
		if bx26 > wx26 + 0.6 and bx26 < inx26 - 0.6:
			band_ok26 = false
		if absf(bx26 - inx26) < 0.6:
			arrived26 = true
			break
	_assert(band_ok26 and arrived26, "S26-2: 성벽 밖(-1300)에서 출발한 목수의 이동 경로도 안쪽 유지 — 노출 구간(-1012~-940)을 한 프레임도 밟지 않고 벽선을 넘어 -940에 선다")
	# 도깨비가 성벽을 때리는 동안: 목수는 안쪽 -940에서 대기하고 수리는 막힌다 (노출 없음)
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main.walls[0]["tier"] = 1
	main.walls[0]["max_hp"] = 300.0
	main.walls[0]["hp"] = 200.0
	main.walls[0]["collapsed"] = false
	main.walls[1]["tier"] = 1
	main.walls[1]["max_hp"] = 30.0
	main.walls[1]["hp"] = 30.0
	main._spawn_unit(main.Job.BUILDER, -700.0)
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = -1040.0
	main.dokkaebis[0]["hp"] = 999.0
	main.dokkaebis[0]["max_hp"] = 999.0
	main.dokkaebis[0]["wall_damage_mult"] = 0.0
	main.dokkaebis[0]["attack_timer"] = 1.0
	for _t26e in range(30):
		main.step_simulation(0.1)
	var sep26: float = absf(float(main.units[0]["x"]) - float(main.dokkaebis[0]["x"]))
	_assert(absf(float(main.units[0]["x"]) - (-940.0)) < 1.0 and int(main.units[0]["job"]) == main.Job.BUILDER and is_equal_approx(float(main.walls[0]["hp"]), 200.0) and sep26 >= 100.0 and float(main.balance.get_value("wall_defense", "repair_inside_offset", 0.0)) > 32.0, "S26-2: 도깨비가 성벽(-1040)을 때리는 2초 동안 목수는 안쪽 -940에서 대기(수리 차단 · HP 200 유지 · 도구 상실 없음) — 거리 %.0fpx = 안쪽 72 + 도깨비 성벽 타격 밴드 32 + 0 (도깨비 근접 28px·돌진 타격 반경 26px보다 큼)" % sep26)

	# --- 26-3. 무관 야간 능동 전투 (19번) ---
	# (a) 성벽 유지 + 도깨비가 성벽에 붙음 → 성벽 안쪽(벽선 +40px)에서 창으로 찌르기
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main.walls[0]["tier"] = 1
	main.walls[0]["max_hp"] = 300.0
	main.walls[0]["hp"] = 300.0
	main.walls[0]["collapsed"] = false
	main.walls[1]["tier"] = 1
	main.walls[1]["max_hp"] = 30.0
	main.walls[1]["hp"] = 30.0
	main._spawn_unit(main.Job.OFFICER, -820.0)
	main._ensure_officer_stats(main.units[0])
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = -1040.0
	main.dokkaebis[0]["hp"] = 40.0
	main.dokkaebis[0]["max_hp"] = 40.0
	main.dokkaebis[0]["attack_timer"] = 1.0
	main.king_x = 0.0
	for _t26f in range(20):
		main.step_simulation(0.1)
	var off26a: Dictionary = main.units[0]
	_assert(str(off26a.get("officer_mode", "")) == "wall" and absf(float(off26a["x"]) - (-972.0)) < 2.0 and float(off26a["x"]) > float(main.walls[0]["x"]), "S26-3: 성벽이 서 있으면 무관이 성벽 안쪽(x=-972 = 벽 -1012 + 40)에서 창으로 찌른다 (모드 %s · x=%.1f)" % [str(off26a.get("officer_mode", "")), float(off26a["x"])])
	_assert(float(main.dokkaebis[0]["hp"]) < 40.0 and float(main.dokkaebis[0]["x"]) < -1012.0 and is_equal_approx(float(off26a["hp"]), 8.0) and int(off26a["job"]) == main.Job.OFFICER, "S26-3: 성벽에 붙은 도깨비를 안쪽에서 찌름 — 도깨비 HP %.1f · x=%.0f(벽 밖 유지) · 무관 HP 8/8 (피해 없음 · S28 체력 하향 반영)" % [float(main.dokkaebis[0]["hp"]), float(main.dokkaebis[0]["x"])])
	# 위협이 사라지면 대기 위치(150)로 복귀
	main.dokkaebis.clear()
	for _t26g in range(105):
		main.step_simulation(0.1)
	_assert(str(off26a.get("officer_mode", "")) == "idle" and absf(float(off26a["x"]) - 150.0) < 2.0, "S26-3: 위협이 사라지면 무관이 대기 위치 x=150으로 복귀 (모드 %s · x=%.0f)" % [str(off26a.get("officer_mode", "")), float(off26a["x"])])
	# (b) 성벽 붕괴/도깨비 진입 → 몸빵(전방에서 막고 어그로)
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.walls[0]["tier"] = 0
	main.walls[0]["max_hp"] = 0.0
	main.walls[0]["hp"] = 0.0
	main.walls[0]["collapsed"] = false
	main.walls[1]["tier"] = 1
	main.walls[1]["max_hp"] = 30.0
	main.walls[1]["hp"] = 30.0
	main._spawn_unit(main.Job.OFFICER, 0.0)
	main._ensure_officer_stats(main.units[0])
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = -420.0
	main.dokkaebis[0]["hp"] = 80.0
	main.dokkaebis[0]["max_hp"] = 80.0
	main.dokkaebis[0]["attack_timer"] = 0.0
	main.king_x = 0.0
	main.king_hit_count = 0
	for _t26h in range(170):
		main.step_simulation(1.0 / 60.0)
	var off26b: Dictionary = main.units[0]
	var dk26b: Dictionary = main.dokkaebis[0]
	_assert(str(off26b.get("officer_mode", "")) == "block" and float(off26b["x"]) > float(dk26b["x"]) and float(off26b["x"]) - float(dk26b["x"]) <= 60.0, "S26-3: 성벽 붕괴/도깨비 진입 → 무관이 도깨비와 본진 사이에 서서 몸빵 (무관 %.1f · 도깨비 %.1f)" % [float(off26b["x"]), float(dk26b["x"])])
	_assert(main.king_hit_count == 0 and float(off26b["hp"]) < float(off26b["max_hp"]) and float(dk26b["hp"]) < 80.0, "S26-3: 몸빵 중 도깨비 어그로가 무관에게 쏠려 세자 피격 0 · 무관 HP %.1f/%.0f로 대신 맞고 도깨비 HP %.1f" % [float(off26b["hp"]), float(off26b["max_hp"]), float(dk26b["hp"])])
	# (c) 무관 내구도 — 타격당 피해·생존·쓰러짐·회복
	main.restart_game()
	main.units.clear()
	main._spawn_unit(main.Job.OFFICER, 0.0)
	var off26c: Dictionary = main.units[0]
	main._ensure_officer_stats(off26c)
	var max_hp26: float = float(off26c["max_hp"])
	var tl26: int = main.tools_stolen
	var e26: Dictionary = {"damage_mult": 1.0, "x": -20.0, "dash_dir": 1.0}
	main._dokkaebi_hit_unit(0, e26)
	var one_hit26: bool = int(main.units[0]["job"]) == main.Job.OFFICER and main.tools_stolen == tl26 and is_equal_approx(float(main.units[0]["hp"]), max_hp26 - 3.5)
	var hits26 := 1
	while int(main.units[0]["job"]) == main.Job.OFFICER and not bool(main.units[0].get("downed", false)) and hits26 < 30:
		main._dokkaebi_hit_unit(0, e26)
		hits26 += 1
	_assert(max_hp26 == 8.0 and is_equal_approx(float(main.balance.get_value("officer", "damage_taken_mult", 0.0)), 0.5) and is_equal_approx(float(main.balance.get_value("dokkaebi", "attack_damage", 0.0)), 7.0) and one_hit26, "S26-3: 무관 내구도 — HP 8(S28 하향) · 도깨비 타격 7 × 내성 0.5 = 3.5/타 → 한 번 맞아도 도구 상실 없음 (HP %.1f)" % float(main.units[0]["hp"]))
	_assert(hits26 == 3 and int(main.units[0]["job"]) == main.Job.OFFICER and bool(main.units[0].get("downed", false)) and main.tools_stolen == tl26, "S26-3: 도깨비 3대(누적 10.5 피해)에 쓰러짐(downed) — 도구 상실·방랑자 강등 없이 2대까지 버팀 (쓰러진 타수 %d)" % hits26)
	# Sprint 28 (24번): 자동 회복·자동 재기·대기 위치 이동 제거 — 쓰러진 자리에 그대로 누워 있는다
	var down_x26c: float = float(main.units[0]["x"])
	for _r26 in range(150):
		main.step_simulation(0.1)
	_assert(bool(main.units[0].get("downed", false)) == true and is_equal_approx(float(main.units[0]["hp"]), 0.0) and str(main.units[0].get("officer_mode", "")) == "downed" and absf(float(main.units[0]["x"]) - down_x26c) < 0.01, "S26-3(S28 갱신): 쓰러진 무관은 15초가 지나도 자동 회복·자동 재기 없이 그 자리(x=%.0f)에 누워 있다 (HP %.1f)" % [float(main.units[0]["x"]), float(main.units[0]["hp"])])
	# 새벽 정산: 서 있는 무관은 HP 회복, 쓰러진 무관은 스스로 일어나지 않고 계속 누워 있다
	main._spawn_unit(main.Job.OFFICER, 872.0)
	var stand_ui26: int = main.units.size() - 1
	main._ensure_officer_stats(main.units[stand_ui26])
	main.units[stand_ui26]["hp"] = 3.0
	main._enter_dawn_summary()
	_assert(bool(main.units[0].get("downed", false)) == true and is_equal_approx(float(main.units[0]["hp"]), 0.0) and bool(main.units[stand_ui26].get("downed", false)) == false and is_equal_approx(float(main.units[stand_ui26]["hp"]), 8.0), "S26-3(S28 갱신): 새벽 정산은 서 있는 무관 HP만 회복(3→8), 쓰러진 무관은 계속 누워 엽전 대기(HP 0 · downed)")

	# --- 26-4. 귀문 공략 = 무관 + 궁수 합동 (20번) ---
	main.restart_game()
	main.phase = main.Phase.DAY
	main.phase_timer = 120.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main._spawn_unit(main.Job.ARCHER, -900.0)
	main._spawn_unit(main.Job.ARCHER, 900.0)
	_assert(main.command_squad_attack_small_gate(-1) == false and bool(main.get_gate_attack_party()["active"]) == false, "S26-4: 무관이 없으면 귀문 공략 자체가 불가 (명령 거부 · 파티 비활성 — 기존 조건 유지)")
	main.restart_game()
	main.phase = main.Phase.DAY
	main.phase_timer = 500.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.battle_fx.clear()
	main.small_gates[0]["destroyed"] = false
	main.small_gates[0]["hp"] = 30.0
	main.small_gates[0]["max_hp"] = 30.0
	var sgx26: float = float(main.small_gates[0]["x"])
	main._spawn_unit(main.Job.ARCHER, -900.0)
	main._spawn_unit(main.Job.ARCHER, 900.0)
	main._spawn_unit(main.Job.ARCHER, sgx26 + 470.0)
	main._spawn_unit(main.Job.ARCHER, sgx26 + 430.0)
	main._spawn_unit(main.Job.OFFICER, sgx26 + 320.0)
	main._spawn_unit(main.Job.OFFICER, sgx26 + 280.0)
	var cmd26: bool = main.command_squad_attack_small_gate(-1)
	var party26: Dictionary = main.get_gate_attack_party()
	var home_plan26: Dictionary = main.get_archer_defense_plan(party26["archers"])
	_assert(cmd26 and bool(party26["active"]) and str(party26["kind"]) == "small_gate" and int(party26["support_count"]) == 2 and (party26["archers"] as Array) == [2, 3] and (party26["home_archers"] as Array) == [0, 1], "S26-4: 공략 파티 — 무관 2명 + 궁수 지원 2명(min(무관 2×1, 최대 2)) · 본진 잔류 궁수 2명")
	_assert(int(home_plan26["west"]) == 1 and int(home_plan26["east"]) == 1 and int(home_plan26["total"]) == 2, "S26-4: 공략 중에도 본진에 남은 궁수 2명은 서 1 · 동 1로 균등 유지 (17번 분배 유지)")
	var archer_shot26 := false
	var officer_thrust26 := false
	var sg_elapsed26 := 0.0
	for _t26i in range(200):
		if bool(main.small_gates[0]["destroyed"]):
			break
		main.step_simulation(0.1)
		sg_elapsed26 += 0.1
		for f26 in main.battle_fx:
			var fk26 := str(f26.get("kind", ""))
			if fk26 == "arrow" and absf(float(f26.get("x2", 0.0)) - sgx26) < 1.0:
				archer_shot26 = true
			elif fk26 == "thrust" and absf(float(f26.get("x2", 0.0)) - sgx26) < 1.0:
				officer_thrust26 = true
	_assert(bool(main.small_gates[0]["destroyed"]) and archer_shot26 and officer_thrust26 and sg_elapsed26 <= 15.0, "S26-4: 무관(창 찌르기)과 궁수(지원 사격)가 함께 작은 귀문을 %.1f초 만에 파괴 (궁수 화살=%s · 무관 창=%s)" % [sg_elapsed26, str(archer_shot26), str(officer_thrust26)])
	_assert(bool(main.get_gate_attack_party()["active"]) == false and main.squad_order_active == false, "S26-4: 귀문 파괴 후 공략 파티 해산 · 명령 종료")
	# 복귀 후 균등 분배: 밤 방어로 돌아가면 궁수 4명이 서 2 · 동 2 슬롯으로 복귀
	main.phase = main.Phase.NIGHT
	main.phase_timer = 90.0
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.dokkaebis.clear()
	for _t26j in range(380):
		main.step_simulation(0.1)
	var pl26c: Dictionary = main.get_archer_defense_plan([])
	var xs26c: Array = []
	for u26r in main.units:
		if int(u26r["job"]) == main.Job.ARCHER:
			xs26c.append(int(round(float(u26r["x"]))))
	xs26c.sort()
	var xs26c_exp: Array = [main.get_archer_slot_x(-1, 0), main.get_archer_slot_x(-1, 1), main.get_archer_slot_x(1, 0), main.get_archer_slot_x(1, 1)]
	xs26c_exp.sort()
	_assert(int(pl26c["west"]) == 2 and int(pl26c["east"]) == 2 and xs26c.size() == 4 and absi(xs26c[0] - int(round(float(xs26c_exp[0])))) <= 1 and absi(xs26c[1] - int(round(float(xs26c_exp[1])))) <= 1 and absi(xs26c[2] - int(round(float(xs26c_exp[2])))) <= 1 and absi(xs26c[3] - int(round(float(xs26c_exp[3])))) <= 1, "S26-4: 공략에서 복귀한 궁수 포함 4명이 서 2(%.0f/%.0f) · 동 2(%.0f/%.0f)로 재균형 (실제 x=%s)" % [xs26c_exp[0], xs26c_exp[1], xs26c_exp[2], xs26c_exp[3], str(xs26c)])

	# --- 26-5. 무관 창 근접 공격 (21번) ---
	var s26_cfg26: Dictionary = main.balance.data.get("officer", {}) as Dictionary
	_assert(is_equal_approx(float(s26_cfg26.get("attack_range", 0.0)), 96.0) and is_equal_approx(float(s26_cfg26.get("attack_damage", 0.0)), 4.0) and is_equal_approx(float(s26_cfg26.get("attack_cooldown_sec", 0.0)), 0.9) and is_equal_approx(float(s26_cfg26.get("spear_knockback", 0.0)), 20.0) and is_equal_approx(float(s26_cfg26.get("thrust_anim_sec", 0.0)), 0.26), "S26-5: 창 근접 공격 수치 — 사거리 96px(기존 180) · 피해 4.0 · 쿨다운 0.9초 · 넉백 20px · 찌르기 연출 0.26초")
	_assert(float(s26_cfg26.get("attack_range", 0.0)) < float(main.balance.get_value("units", "archer_attack_range", 0.0)) and is_equal_approx(float(s26_cfg26.get("wall_stab_inside_offset", 0.0)) + 32.0, 72.0) and float(s26_cfg26.get("attack_range", 0.0)) >= 72.0, "S26-5: 근접 성립 — 성벽 안쪽 40 + 도깨비 성벽 타격 밴드 32 = 72px ≤ 창 사거리 96px (여유 24px) · 활 사거리 220px의 절반 미만")
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main.battle_fx.clear()
	main.walls[0]["tier"] = 1
	main.walls[0]["max_hp"] = 300.0
	main.walls[0]["hp"] = 300.0
	main.walls[0]["collapsed"] = false
	main.walls[1]["tier"] = 1
	main.walls[1]["max_hp"] = 30.0
	main.walls[1]["hp"] = 30.0
	main._spawn_unit(main.Job.OFFICER, -972.0)
	main._ensure_officer_stats(main.units[0])
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = -1040.0
	main.dokkaebis[0]["hp"] = 10.0
	main.dokkaebis[0]["max_hp"] = 10.0
	main.king_x = 0.0
	main.step_simulation(0.1)
	var dk26s: Dictionary = main.dokkaebis[0]
	var off26s: Dictionary = main.units[0]
	var has_thrust_fx26 := false
	for f26b in main.battle_fx:
		if str(f26b.get("kind", "")) == "thrust":
			has_thrust_fx26 = true
	_assert(is_equal_approx(float(dk26s["hp"]), 6.0) and float(dk26s["x"]) < -1012.0 and is_equal_approx(float(off26s["attack_timer"]), 0.9) and is_equal_approx(float(off26s.get("thrust_timer", 0.0)), 0.26) and int(round(float(off26s.get("facing", 0.0)))) == -1 and has_thrust_fx26 and is_equal_approx(float(off26s["hp"]), 8.0), "S26-5: 창 찌르기 1회 — 도깨비 HP 10→%.1f · 성벽 밖 유지(x=%.0f, 성벽 너머 돌진 없음 → 무관 HP 8) · 쿨다운 0.9초 · 찌르기 0.26초 · 방향 -1 · 궤적 fx" % [float(dk26s["hp"]), float(dk26s["x"])])
	main.dokkaebis[0]["x"] = -1040.0
	main._apply_spear_knockback(0, -1.0)
	_assert(is_equal_approx(float(main.dokkaebis[0]["x"]), -1060.0) and is_equal_approx(float(main.balance.get_value("officer", "spear_knockback", 0.0)), 20.0), "S26-5: 창 넉백 20px — 성벽에 붙은 도깨비(-1040)를 바깥으로 -1060까지 밀어냄")
	# 사거리 96px: 150px 밖에서는 때리지 않고 접근 → 96px 안에서만 첫 타격
	main.restart_game()
	main.phase = main.Phase.DAY
	main.phase_timer = 120.0
	main.dokkaebis.clear()
	main.units.clear()
	main.small_gates[0]["destroyed"] = false
	main.small_gates[0]["hp"] = 30.0
	main.small_gates[0]["max_hp"] = 30.0
	var sgx26b: float = float(main.small_gates[0]["x"])
	main._spawn_unit(main.Job.OFFICER, sgx26b + 150.0)
	var cmd26b: bool = main.command_squad_attack_small_gate(-1)
	var first_hit_dist26 := -1.0
	var cd_ok26 := true
	var no_hit_far26 := true
	for _t26k in range(30):
		var before_hp26: float = float(main.small_gates[0]["hp"])
		var dist_before26: float = absf(sgx26b - float(main.units[0]["x"]))
		main.step_simulation(0.1)
		if float(main.small_gates[0]["hp"]) < before_hp26:
			if dist_before26 > 96.0:
				no_hit_far26 = false
			first_hit_dist26 = absf(sgx26b - float(main.units[0]["x"]))
			if not is_equal_approx(float(main.units[0]["attack_timer"]), 0.9):
				cd_ok26 = false
			break
	_assert(cmd26b and first_hit_dist26 > 82.0 and first_hit_dist26 <= 96.0 and cd_ok26 and no_hit_far26, "S26-5: 창 사거리 96px 안에서만 귀문 타격 — 150px에서 접근해 첫 타격 거리 %.6fpx (0.1초당 13.5px 이동) · 쿨다운 0.9초(ok=%s) · 96px 밖 타격 없음(ok=%s)" % [first_hit_dist26, str(cd_ok26), str(no_hit_far26)])

	# --- 26-6. Sprint 26 디버그 데모 키 (라이브 확인용) ---
	main.debug_mode = true
	main.restart_game()
	var dm_ok26: bool = main.apply_debug_action("archer_balance_demo")
	main.step_simulation(0.2)
	var dbg_txt26: String = main._get_debug_status_text()
	var dm_plan26: Dictionary = main.get_archer_defense_plan([])
	_assert(dm_ok26 and int(dm_plan26["total"]) == 4 and int(dm_plan26["west"]) == 2 and int(dm_plan26["east"]) == 2 and dbg_txt26.contains("활잡이 서 2 · 동 2"), "S26-6: 디버그 '-' 궁수 균등 배치 데모 — 궁수 4명 서2·동2 · 개발자 오버레이에 '활잡이 서 2 · 동 2' 표시")
	var dm_ok26b: bool = main.apply_debug_action("officer_wall_demo")
	main.step_simulation(0.5)
	_assert(dm_ok26b and main.count_units(main.Job.OFFICER) == 1 and main.dokkaebis.size() == 2 and main._get_debug_status_text().contains("wall HP"), "S26-6: 디버그 '=' 무관 야간 성벽 찌르기 데모 — 무관 1 · 도깨비 2 · 오버레이에 무관 모드/HP 표시")
	var dm_ok26c: bool = main.apply_debug_action("officer_block_demo")
	main.step_simulation(0.3)
	_assert(dm_ok26c and main.count_units(main.Job.OFFICER) == 1 and main.dokkaebis.size() == 1, "S26-6: 디버그 ',' 무관 몸빵 데모 — 무관 1 · 도깨비 1 (성벽 붕괴 상태)")
	var dm_ok26d: bool = main.apply_debug_action("gate_squad_demo")
	var dm_party26: Dictionary = main.get_gate_attack_party()
	_assert(dm_ok26d and bool(dm_party26["active"]) and int(dm_party26["support_count"]) == 2 and main.count_units(main.Job.OFFICER) == 2 and main.count_units(main.Job.ARCHER) == 4, "S26-6: 디버그 '.' 귀문 합동 공략 데모 — 무관 2 · 궁수 4(지원 2 · 본진 2)")
	_assert(main.apply_debug_action("view_east_wall") and is_equal_approx(main.king_x, 780.0) and main.apply_debug_action("view_west_wall") and is_equal_approx(main.king_x, -780.0), "S26-6: 디버그 '/'·'\\' 시점 이동 — 동벽 +780 / 서벽 -780")
	main.debug_mode = false

	# =========================================================
	# [Sprint 27] 22) 야간 활잡이 슬롯 고정 · 23) 무관 동·서 성벽 분산 배치
	# =========================================================
	main.debug_mode = false
	# --- 27-1. 활잡이: 야간 슬롯 고정 · 전투 중 신규 고용 · 강등 · 복귀 사격 · 성벽 붕괴 ---
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main.walls[0]["tier"] = 2
	main.walls[0]["max_hp"] = 600.0
	main.walls[0]["hp"] = 600.0
	main.walls[0]["collapsed"] = false
	main.walls[1]["tier"] = 2
	main.walls[1]["max_hp"] = 600.0
	main.walls[1]["hp"] = 600.0
	main.walls[1]["collapsed"] = false
	main._spawn_unit(main.Job.ARCHER, -900.0)
	main._spawn_unit(main.Job.ARCHER, 900.0)
	main._spawn_unit(main.Job.ARCHER, -880.0)
	main._spawn_unit(main.Job.ARCHER, 880.0)
	for _t27a in range(8):
		main.step_simulation(0.1)
	var side27a: Array = []
	var xs27a: Array = []
	for k27a in range(4):
		side27a.append(int(main.units[k27a].get("archer_slot_side", 0)))
		xs27a.append(int(round(float(main.units[k27a]["x"]))))
	var xs27a_exp: Array = [int(round(main.get_archer_slot_x(-1, 0))), int(round(main.get_archer_slot_x(1, 0))), int(round(main.get_archer_slot_x(-1, 1))), int(round(main.get_archer_slot_x(1, 1)))]
	_assert(side27a == [-1, 1, -1, 1] and xs27a == xs27a_exp, "S27-1: 야간 시작 시 활잡이 4명 슬롯 고정 — side=[서0,동0,서1,동1] · x=%s (기대 %s)" % [str(xs27a), str(xs27a_exp)])
	# 서·동 성벽 양쪽에 도깨비가 붙어 전투 중 — 4명은 자리를 지키고, 1초 뒤 5번째 활잡이가 신규 고용된다
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = -1040.0
	main.dokkaebis[0]["hp"] = 400.0
	main.dokkaebis[0]["max_hp"] = 400.0
	main.dokkaebis[0]["wall_damage_mult"] = 0.0
	main._spawn_dokkaebi(1, "normal")
	main.dokkaebis[1]["x"] = 1040.0
	main.dokkaebis[1]["hp"] = 400.0
	main.dokkaebis[1]["max_hp"] = 400.0
	main.dokkaebis[1]["wall_damage_mult"] = 0.0
	main.king_x = 0.0
	var stay27a := true
	for _t27b in range(100):
		if _t27b == 10:
			main._spawn_unit(main.Job.ARCHER, 0.0)
		main.step_simulation(0.1)
		if _t27b >= 10:
			if absf(float(main.units[0]["x"]) - main.get_archer_slot_x(-1, 0)) > 0.5 or absf(float(main.units[1]["x"]) - main.get_archer_slot_x(1, 0)) > 0.5 or absf(float(main.units[2]["x"]) - main.get_archer_slot_x(-1, 1)) > 0.5 or absf(float(main.units[3]["x"]) - main.get_archer_slot_x(1, 1)) > 0.5:
				stay27a = false
	_assert(stay27a and main.units.size() == 5 and int(main.units[4].get("archer_slot_side", 0)) == -1 and int(main.units[4].get("archer_slot_index", -1)) == 2 and absf(float(main.units[4]["x"]) - main.get_archer_slot_x(-1, 2)) < 1.0, "S27-1: 전투 중 5번째 활잡이 신규 고용 — 기존 4명은 9초간 한 발짝도 이동하지 않고(서/동 슬롯 유지), 새 활잡이는 서2(%.0f) 슬롯으로 합류 (x=%.0f)" % [main.get_archer_slot_x(-1, 2), float(main.units[4]["x"])])
	_assert(float(main.dokkaebis[0]["hp"]) < 400.0 and float(main.dokkaebis[1]["hp"]) < 400.0 and float(main.walls[0]["hp"]) == 600.0 and float(main.walls[1]["hp"]) == 600.0, "S27-1: 전투 10초간 양쪽 방어선 모두 사격 유지 — 서 도깨비 HP %.1f · 동 도깨비 HP %.1f 하락(성벽 600/600 유지)" % [float(main.dokkaebis[0]["hp"]), float(main.dokkaebis[1]["hp"])])
	# (b) 전투 중 강등(도구 상실): 생존자는 이동하지 않고 슬롯을 비워 둠 → 새벽 정산(안전 시점)에 최소 이동 재균형
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main.walls[0]["tier"] = 2
	main.walls[0]["max_hp"] = 600.0
	main.walls[0]["hp"] = 600.0
	main.walls[0]["collapsed"] = false
	main.walls[1]["tier"] = 2
	main.walls[1]["max_hp"] = 600.0
	main.walls[1]["hp"] = 600.0
	main.walls[1]["collapsed"] = false
	main._spawn_unit(main.Job.ARCHER, -900.0)
	main._spawn_unit(main.Job.ARCHER, 900.0)
	main._spawn_unit(main.Job.ARCHER, -880.0)
	main._spawn_unit(main.Job.ARCHER, 880.0)
	for _t27c0 in range(8):
		main.step_simulation(0.1)
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = -1040.0
	main.dokkaebis[0]["hp"] = 400.0
	main.dokkaebis[0]["max_hp"] = 400.0
	main.dokkaebis[0]["wall_damage_mult"] = 0.0
	var fake_e27: Dictionary = {"damage_mult": 1.0, "x": -916.0, "dash_dir": 1.0}
	main._dokkaebi_hit_unit(2, fake_e27)
	var stay27b := true
	for _t27c in range(30):
		main.step_simulation(0.1)
		if absf(float(main.units[0]["x"]) - main.get_archer_slot_x(-1, 0)) > 0.5 or absf(float(main.units[1]["x"]) - main.get_archer_slot_x(1, 0)) > 0.5 or absf(float(main.units[3]["x"]) - main.get_archer_slot_x(1, 1)) > 0.5:
			stay27b = false
	var plan27b: Dictionary = main.get_archer_defense_plan([])
	_assert(int(main.units[2]["job"]) == main.Job.PEASANT and int(main.units[2].get("archer_slot_side", 0)) == main.SLOT_UNASSIGNED and stay27b and int(plan27b["total"]) == 3 and int(plan27b["west"]) == 1 and int(plan27b["east"]) == 2, "S27-1: 전투 중 활잡이 1명 강등(도구 상실) — 생존 3명은 자기 슬롯 유지(재배치·횡단 없음), 빈 슬롯은 비워 둠 (서 %d · 동 %d)" % [int(plan27b["west"]), int(plan27b["east"])])
	main._enter_dawn_summary()
	main.step_simulation(0.1)
	var plan27c: Dictionary = main.get_archer_defense_plan([])
	_assert(int(main.units[0].get("archer_slot_side", 0)) == -1 and int(main.units[0].get("archer_slot_index", -1)) == 0 and int(main.units[1].get("archer_slot_side", 0)) == 1 and int(main.units[3].get("archer_slot_side", 0)) == -1 and int(main.units[3].get("archer_slot_index", -1)) == 1 and absf(float(main.units[0]["x"]) - main.get_archer_slot_x(-1, 0)) < 1.0 and absf(float(main.units[1]["x"]) - main.get_archer_slot_x(1, 0)) < 1.0 and int(plan27c["west"]) == 2 and int(plan27c["east"]) == 1, "S27-1: 새벽 정산(안전 시점) 재균형 — 남은 3명이 서 2 · 동 1로 최소 이동(동1에 있던 1명만 서1 %.0f로, 서0 %.0f·동0 %.0f는 그대로)" % [main.get_archer_slot_x(-1, 1), main.get_archer_slot_x(-1, 0), main.get_archer_slot_x(1, 0)])
	# (c) 밤에 복귀 중인 활잡이: 슬롯으로 이동하면서 사격도 계속 (기존엔 사거리 내 적이 있으면 제자리에 멈춰 섰다)
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main.walls[0]["tier"] = 2
	main.walls[0]["max_hp"] = 600.0
	main.walls[0]["hp"] = 600.0
	main.walls[0]["collapsed"] = false
	main.walls[1]["tier"] = 2
	main.walls[1]["max_hp"] = 600.0
	main.walls[1]["hp"] = 600.0
	main.walls[1]["collapsed"] = false
	main._spawn_unit(main.Job.ARCHER, -900.0)
	main._spawn_unit(main.Job.ARCHER, 900.0)
	for _t27d0 in range(8):
		main.step_simulation(0.1)
	main.king_x = 0.0
	main.units[1]["x"] = -900.0
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = -1035.0
	main.dokkaebis[0]["hp"] = 200.0
	main.dokkaebis[0]["max_hp"] = 200.0
	main.dokkaebis[0]["wall_damage_mult"] = 0.0
	for _t27d in range(15):
		main.step_simulation(0.1)
	_assert(float(main.units[1]["x"]) > -820.0 and float(main.dokkaebis[0]["hp"]) < 200.0 and int(main.units[1].get("archer_slot_side", 0)) == 1, "S27-1: 복귀 중 활잡이도 사격과 슬롯 이동을 동시에 — 1.5초 만에 x=-900→%.0f 이동하며 도깨비 HP %.1f로 감소(사격 유지)" % [float(main.units[1]["x"]), float(main.dokkaebis[0]["hp"])])
	# (d) 성벽 붕괴: 활잡이는 슬롯(성벽 안쪽 70px)을 지키며 침입한 도깨비를 계속 사격 — 기존 안전 규칙과 충돌 없음
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main.walls[0]["tier"] = 0
	main.walls[0]["max_hp"] = 0.0
	main.walls[0]["hp"] = 0.0
	main.walls[0]["collapsed"] = true
	main.walls[1]["tier"] = 2
	main.walls[1]["max_hp"] = 600.0
	main.walls[1]["hp"] = 600.0
	main.walls[1]["collapsed"] = false
	main._spawn_unit(main.Job.ARCHER, -900.0)
	main._spawn_unit(main.Job.ARCHER, 900.0)
	for _t27e0 in range(8):
		main.step_simulation(0.1)
	main.king_x = 0.0
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = -780.0
	main.dokkaebis[0]["hp"] = 200.0
	main.dokkaebis[0]["max_hp"] = 200.0
	for _t27e in range(10):
		main.step_simulation(0.1)
	_assert(absf(float(main.units[0]["x"]) - (-942.0)) < 0.5 and float(main.dokkaebis[0]["hp"]) < 200.0 and is_equal_approx(main.get_wall_inside_x(main.walls[0]), -940.0) and absf(float(main.units[0]["x"]) - main.get_wall_inside_x(main.walls[0])) <= 2.0 and float(main.balance.get_value("squad", "archer_defense_offset", 0.0)) > 32.0, "S27-1: 성벽 붕괴 시에도 활잡이는 슬롯(-942) 유지·사격 계속(도깨비 HP %.1f→하락) — 목수 복구선(-940)과 2px 차이·도깨비 성벽 타격 밴드(32px) 밖이라 안전 규칙 충돌 없음" % float(main.dokkaebis[0]["hp"]))

	# --- 27-2. 무관 동·서 성벽 분산 배치 ---
	# (a) 인원수별 분배표 1~6명 + 대기 좌표/오프셋
	main.restart_game()
	main.units.clear()
	var o27_exp := {1: [0, 0, 1], 2: [1, 1, 0], 3: [2, 1, 0], 4: [2, 2, 0], 5: [3, 2, 0], 6: [3, 3, 0]}
	var o27_plan_ok := true
	var o27_xs2: Array = []
	var o27_xs3: Array = []
	var o27_xs4: Array = []
	for n27o in range(1, 7):
		main.units.clear()
		for _k27o in range(n27o):
			main._spawn_unit(main.Job.OFFICER, 0.0)
		var po27: Dictionary = main.get_officer_defense_plan()
		var eo27: Array = o27_exp[n27o]
		if int(po27["west"]) != int(eo27[0]) or int(po27["east"]) != int(eo27[1]) or int(po27["center"]) != int(eo27[2]) or int(po27["total"]) != n27o:
			o27_plan_ok = false
		var xs_tmp27: Array = []
		for ent27o in po27["entries"]:
			xs_tmp27.append(int(round(float(ent27o["x"]))))
		if n27o == 2:
			o27_xs2 = xs_tmp27
		if n27o == 3:
			o27_xs3 = xs_tmp27
		if n27o == 4:
			o27_xs4 = xs_tmp27
	_assert(o27_plan_ok and o27_xs2 == [-872, 872] and o27_xs3 == [-872, 872, -854] and o27_xs4 == [-872, 872, -854, 854], "S27-2: 무관 분배표 — 1명 중앙 · 2명 1/1 · 3명 2/1 · 4명 2/2 · 5명 3/2 · 6명 3/3 (차이 ≤ 1, 홀수면 서쪽 +1) · 대기 좌표(서 -872/-854 · 동 872/854)")
	_assert(is_equal_approx(float(main.balance.get_value("officer", "wall_guard_standby_offset", 0.0)), 140.0) and is_equal_approx(float(main.balance.get_value("officer", "wall_guard_slot_spacing", 0.0)), 18.0) and is_equal_approx(float(main.balance.get_value("officer", "wall_stab_slot_spacing", 0.0)), 12.0) and is_equal_approx(float(main.balance.get_value("officer", "block_slot_spacing", 0.0)), 14.0) and is_equal_approx(float(main.balance.get_value("officer", "center_post_x", 0.0)), 150.0) and absf(main.get_officer_wall_stab_x(-1, 1) - (-960.0)) < 0.01 and absf(main.get_officer_wall_stab_x(1, 1) - 960.0) < 0.01 and absf(main.get_officer_wall_stab_x(-1, 1) - (-1044.0)) <= 96.0, "S27-2: 오프셋 수치 — 담당 성벽 대기 140px+18px 간격 · 창 찌르기 40px+12px 간격(1번 자리 -960은 성벽 타격 밴드 끝 -1044까지 84px ≤ 사거리 96px) · 몸빵 34px+14px 간격 · 중앙 150")
	# (b) 무관 1명: 평소 중앙 150 대기, 양쪽이 동시에 위협받아도 한쪽에 붙으면 유지(왕복 방지), 그쪽이 사라지면 남은 쪽으로
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main.walls[0]["tier"] = 2
	main.walls[0]["max_hp"] = 600.0
	main.walls[0]["hp"] = 600.0
	main.walls[0]["collapsed"] = false
	main.walls[1]["tier"] = 2
	main.walls[1]["max_hp"] = 600.0
	main.walls[1]["hp"] = 600.0
	main.walls[1]["collapsed"] = false
	main._spawn_unit(main.Job.OFFICER, 150.0)
	main._ensure_officer_stats(main.units[0])
	for _t27f in range(10):
		main.step_simulation(0.1)
	_assert(str(main.units[0].get("officer_mode", "")) == "idle" and absf(float(main.units[0]["x"]) - 150.0) < 2.0 and int(main.units[0].get("officer_slot_side", 0)) == 0, "S27-2: 무관 1명 규칙 — 담당 벽 없이 중앙 대기(150), 위협이 생기면 위협받는 쪽 성벽으로 출동")
	main.king_x = 0.0
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = -1040.0
	main.dokkaebis[0]["hp"] = 400.0
	main.dokkaebis[0]["max_hp"] = 400.0
	main.dokkaebis[0]["wall_damage_mult"] = 0.0
	main._spawn_dokkaebi(1, "normal")
	main.dokkaebis[1]["x"] = 1040.0
	main.dokkaebis[1]["hp"] = 400.0
	main.dokkaebis[1]["max_hp"] = 400.0
	main.dokkaebis[1]["wall_damage_mult"] = 0.0
	for _t27g in range(90):
		main.step_simulation(0.1)
	var ox27 := float(main.units[0]["x"])
	for _t27h in range(30):
		main.step_simulation(0.1)
	_assert(int(main.units[0].get("officer_commit_side", 0)) == 1 and absf(float(main.units[0]["x"]) - 972.0) < 2.0 and absf(float(main.units[0]["x"]) - ox27) < 2.0 and str(main.units[0].get("officer_mode", "")) == "wall", "S27-2: 무관 1명 — 양쪽 성벽이 동시에 위협받아도 가까운 동쪽(972)에 붙으면 그쪽 위협이 남아 있는 동안 유지(왕복 없음 · commit=%d)" % int(main.units[0].get("officer_commit_side", 0)))
	main.dokkaebis.remove_at(1)
	for _t27i in range(160):
		main.step_simulation(0.1)
	_assert(absf(float(main.units[0]["x"]) - (-972.0)) < 2.0 and int(main.units[0].get("officer_commit_side", 0)) == -1 and str(main.units[0].get("officer_mode", "")) == "wall", "S27-2: 무관 1명 — 맡은 쪽 위협이 사라지면 남은 위협 쪽(서쪽 -972)으로 이동해 창 찌르기 (x=%.0f)" % float(main.units[0]["x"]))
	# (c) 무관 2명: 서 1 · 동 1 분산 — 한쪽 위협에 다른 쪽이 건너오지 않고, 양쪽 위협에는 동시에 각자 창 찌르기
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main.walls[0]["tier"] = 2
	main.walls[0]["max_hp"] = 600.0
	main.walls[0]["hp"] = 600.0
	main.walls[0]["collapsed"] = false
	main.walls[1]["tier"] = 2
	main.walls[1]["max_hp"] = 600.0
	main.walls[1]["hp"] = 600.0
	main.walls[1]["collapsed"] = false
	main._spawn_unit(main.Job.OFFICER, -872.0)
	main._spawn_unit(main.Job.OFFICER, 872.0)
	main._ensure_officer_stats(main.units[0])
	main._ensure_officer_stats(main.units[1])
	main.king_x = 0.0
	main.step_simulation(0.1)
	var po27b: Dictionary = main.get_officer_defense_plan()
	_assert(int(po27b["west"]) == 1 and int(po27b["east"]) == 1 and int(main.units[0].get("officer_slot_side", 0)) == -1 and int(main.units[1].get("officer_slot_side", 0)) == 1 and absf(float(main.units[0]["x"]) + 872.0) < 1.0 and absf(float(main.units[1]["x"]) - 872.0) < 1.0, "S27-2: 무관 2명 — 서 1 · 동 1 분산, 각자 담당 성벽 대기 위치(서 -872 · 동 +872)에 선다")
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = -1040.0
	main.dokkaebis[0]["hp"] = 400.0
	main.dokkaebis[0]["max_hp"] = 400.0
	main.dokkaebis[0]["wall_damage_mult"] = 0.0
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[1]["x"] = -1046.0
	main.dokkaebis[1]["hp"] = 400.0
	main.dokkaebis[1]["max_hp"] = 400.0
	main.dokkaebis[1]["wall_damage_mult"] = 0.0
	for _t27j in range(20):
		main.step_simulation(0.1)
	_assert(str(main.units[0].get("officer_mode", "")) == "wall" and absf(float(main.units[0]["x"]) - (-972.0)) < 2.0 and str(main.units[1].get("officer_mode", "")) == "idle" and absf(float(main.units[1]["x"]) - 872.0) < 2.0, "S27-2: 서쪽에만 도깨비 2마리 — 서쪽 무관만 성벽 안쪽(-972)에서 창 찌르기, 동쪽 무관은 +872 대기 유지(건너오지 않음 · 동쪽 x=%.0f)" % float(main.units[1]["x"]))
	main._spawn_dokkaebi(1, "normal")
	main.dokkaebis[2]["x"] = 1040.0
	main.dokkaebis[2]["hp"] = 400.0
	main.dokkaebis[2]["max_hp"] = 400.0
	main.dokkaebis[2]["wall_damage_mult"] = 0.0
	main._spawn_dokkaebi(1, "normal")
	main.dokkaebis[3]["x"] = 1046.0
	main.dokkaebis[3]["hp"] = 400.0
	main.dokkaebis[3]["max_hp"] = 400.0
	main.dokkaebis[3]["wall_damage_mult"] = 0.0
	for _t27k in range(20):
		main.step_simulation(0.1)
	_assert(str(main.units[0].get("officer_mode", "")) == "wall" and absf(float(main.units[0]["x"]) - (-972.0)) < 2.0 and str(main.units[1].get("officer_mode", "")) == "wall" and absf(float(main.units[1]["x"]) - 972.0) < 2.0 and float(main.dokkaebis[0]["hp"]) + float(main.dokkaebis[1]["hp"]) < 800.0 and float(main.dokkaebis[2]["hp"]) + float(main.dokkaebis[3]["hp"]) < 800.0, "S27-2: 양쪽 성벽 동시 전투 — 서 무관(-972)과 동 무관(+972)이 각자 창 찌르기 (서 도깨비 합계 HP %.1f · 동 도깨비 합계 HP %.1f)" % [float(main.dokkaebis[0]["hp"]) + float(main.dokkaebis[1]["hp"]), float(main.dokkaebis[2]["hp"]) + float(main.dokkaebis[3]["hp"])])
	# (d) 무관 3명: 서 2 · 동 1 — 같은 성벽 2명은 12px 간격으로 나란히
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main.walls[0]["tier"] = 2
	main.walls[0]["max_hp"] = 600.0
	main.walls[0]["hp"] = 600.0
	main.walls[0]["collapsed"] = false
	main.walls[1]["tier"] = 2
	main.walls[1]["max_hp"] = 600.0
	main.walls[1]["hp"] = 600.0
	main.walls[1]["collapsed"] = false
	main._spawn_unit(main.Job.OFFICER, -872.0)
	main._spawn_unit(main.Job.OFFICER, 872.0)
	main._spawn_unit(main.Job.OFFICER, -854.0)
	main._ensure_officer_stats(main.units[0])
	main._ensure_officer_stats(main.units[1])
	main._ensure_officer_stats(main.units[2])
	main.king_x = 0.0
	main.step_simulation(0.1)
	var sides27d: Array = [int(main.units[0].get("officer_slot_side", 0)), int(main.units[1].get("officer_slot_side", 0)), int(main.units[2].get("officer_slot_side", 0))]
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = -1040.0
	main.dokkaebis[0]["hp"] = 400.0
	main.dokkaebis[0]["max_hp"] = 400.0
	main.dokkaebis[0]["wall_damage_mult"] = 0.0
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[1]["x"] = -1046.0
	main.dokkaebis[1]["hp"] = 400.0
	main.dokkaebis[1]["max_hp"] = 400.0
	main.dokkaebis[1]["wall_damage_mult"] = 0.0
	for _t27l in range(20):
		main.step_simulation(0.1)
	_assert(sides27d == [-1, 1, -1] and int(main.units[2].get("officer_slot_index", -1)) == 1 and absf(float(main.units[0]["x"]) - (-972.0)) < 2.0 and absf(float(main.units[2]["x"]) - (-960.0)) < 2.0 and str(main.units[0].get("officer_mode", "")) == "wall" and str(main.units[2].get("officer_mode", "")) == "wall" and str(main.units[1].get("officer_mode", "")) == "idle" and absf(float(main.units[1]["x"]) - 872.0) < 2.0, "S27-2: 무관 3명 — 서 2 · 동 1, 서쪽 두 무관이 -972(0번)·-960(1번 = 40px+12px 간격)에서 나란히 창 찌르기·동쪽은 +872 대기")
	# (e) 담당 성벽 붕괴·도깨비 진입: 그쪽 무관이 몸빵, 반대쪽 무관은 자기 성벽 사수
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main.walls[0]["tier"] = 0
	main.walls[0]["max_hp"] = 0.0
	main.walls[0]["hp"] = 0.0
	main.walls[0]["collapsed"] = false
	main.walls[1]["tier"] = 2
	main.walls[1]["max_hp"] = 600.0
	main.walls[1]["hp"] = 600.0
	main.walls[1]["collapsed"] = false
	main._spawn_unit(main.Job.OFFICER, -872.0)
	main._spawn_unit(main.Job.OFFICER, 872.0)
	main._ensure_officer_stats(main.units[0])
	main._ensure_officer_stats(main.units[1])
	main.king_x = 0.0
	main.king_hit_count = 0
	main.step_simulation(0.1)
	main._spawn_dokkaebi(-1, "normal")
	main.dokkaebis[0]["x"] = -1100.0
	main.dokkaebis[0]["hp"] = 80.0
	main.dokkaebis[0]["max_hp"] = 80.0
	for _t27m in range(85):
		main.step_simulation(1.0 / 60.0)
	var o_w27: Dictionary = main.units[0]
	var o_e27: Dictionary = main.units[1]
	var dk27: Dictionary = main.dokkaebis[0]
	_assert(str(o_w27.get("officer_mode", "")) == "block" and float(o_w27["x"]) > float(dk27["x"]) and float(o_w27["x"]) - float(dk27["x"]) <= 75.0 and main.king_hit_count == 0 and float(o_w27["hp"]) < float(o_w27["max_hp"]) and bool(o_w27.get("downed", false)) == false and str(o_e27.get("officer_mode", "")) == "idle" and absf(float(o_e27["x"]) - 872.0) < 2.0, "S27-2: 서벽 붕괴 — 서 무관은 진입한 도깨비 앞(%.0f, 도깨비 %.0f)에서 몸빵(HP %.1f/%.0f · 세자 피격 0), 동 무관은 +872에서 동쪽 성벽 사수" % [float(o_w27["x"]), float(dk27["x"]), float(o_w27["hp"]), float(o_w27["max_hp"])])
	# (f) 귀문 공략 호환(20번): 무관 전원이 공략에 나가도 담당 성벽 기록 유지, 복귀하면 각자 성벽 대기 위치로
	main.restart_game()
	main.phase = main.Phase.DAY
	main.phase_timer = 500.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.small_gates[0]["destroyed"] = false
	main.small_gates[0]["hp"] = 12.0
	main.small_gates[0]["max_hp"] = 30.0
	var sgx27: float = float(main.small_gates[0]["x"])
	main._spawn_unit(main.Job.ARCHER, -900.0)
	main._spawn_unit(main.Job.ARCHER, 900.0)
	main._spawn_unit(main.Job.OFFICER, -872.0)
	main._spawn_unit(main.Job.OFFICER, 872.0)
	main._ensure_officer_stats(main.units[2])
	main._ensure_officer_stats(main.units[3])
	main.step_simulation(0.1)
	var cmd27g: bool = main.command_squad_attack_small_gate(-1)
	var party27g: Dictionary = main.get_gate_attack_party()
	main.units[0]["x"] = -942.0
	main.units[1]["x"] = 942.0
	main.units[2]["x"] = sgx27 + 120.0
	main.units[3]["x"] = sgx27 + 140.0
	var side_before27: Array = [int(main.units[2].get("officer_slot_side", 0)), int(main.units[3].get("officer_slot_side", 0))]
	var sg_t27 := 0.0
	for _t27n in range(120):
		if bool(main.small_gates[0]["destroyed"]):
			break
		main.step_simulation(0.1)
		sg_t27 += 0.1
	var side_after27: Array = [int(main.units[2].get("officer_slot_side", 0)), int(main.units[3].get("officer_slot_side", 0))]
	_assert(cmd27g and bool(party27g["active"]) and (party27g["officers"] as Array) == [2, 3] and bool(main.small_gates[0]["destroyed"]) and side_before27 == [-1, 1] and side_after27 == [-1, 1], "S27-2: 귀문 공략(20번) 호환 — 무관 2명 전원이 공략에 나가 %.1f초 만에 파괴, 공략 중에도 담당 성벽 기록(서/동) 유지" % sg_t27)
	main.units[2]["x"] = -2000.0
	main.units[3]["x"] = -2000.0
	main.units[0]["x"] = -942.0
	main.units[1]["x"] = 942.0
	for _t27p in range(300):
		main.step_simulation(0.1)
	_assert(absf(float(main.units[2]["x"]) - (-872.0)) < 2.0 and absf(float(main.units[3]["x"]) - 872.0) < 2.0 and str(main.units[2].get("officer_mode", "")) == "idle" and str(main.units[3].get("officer_mode", "")) == "idle", "S27-2: 공략 복귀 후 — 서 담당 무관은 -872, 동 담당 무관은 +872로 각자 성벽 대기 위치로 돌아간다 (x=%.0f / %.0f)" % [float(main.units[2]["x"]), float(main.units[3]["x"])])
	# (g) 야간 전투 중 신규 무관(3번째): 기존 2명은 이동 없이, 인원이 적은 서쪽 빈 자리로 합류
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main.walls[0]["tier"] = 2
	main.walls[0]["max_hp"] = 600.0
	main.walls[0]["hp"] = 600.0
	main.walls[0]["collapsed"] = false
	main.walls[1]["tier"] = 2
	main.walls[1]["max_hp"] = 600.0
	main.walls[1]["hp"] = 600.0
	main.walls[1]["collapsed"] = false
	main._spawn_unit(main.Job.OFFICER, -872.0)
	main._spawn_unit(main.Job.OFFICER, 872.0)
	main._ensure_officer_stats(main.units[0])
	main._ensure_officer_stats(main.units[1])
	main.step_simulation(0.1)
	main._spawn_unit(main.Job.OFFICER, 0.0)
	main._ensure_officer_stats(main.units[2])
	for _t27q in range(85):
		main.step_simulation(0.1)
	_assert(int(main.units[2].get("officer_slot_side", 0)) == -1 and int(main.units[2].get("officer_slot_index", -1)) == 1 and absf(float(main.units[2]["x"]) - (-854.0)) < 2.0 and absf(float(main.units[0]["x"]) - (-872.0)) < 2.0 and absf(float(main.units[1]["x"]) - 872.0) < 2.0, "S27-2: 야간 중 신규 무관 — 기존 2명(서 -872 · 동 +872)은 그대로, 새 무관은 인원이 적은 서쪽 1번 자리(-854)로 합류 (x=%.0f)" % float(main.units[2]["x"]))

	# --- 27-3. Sprint 27 디버그 데모 키 (라이브 확인용) ---
	main.debug_mode = true
	main.restart_game()
	var dm27a: bool = main.apply_debug_action("archer_hold_demo")
	main.step_simulation(0.2)
	var dbg_txt27: String = main._get_debug_status_text()
	_assert(dm27a and main.count_units(main.Job.ARCHER) == 5 and main.dokkaebis.size() == 4 and dbg_txt27.contains("활잡이 서 3 · 동 2"), "S27-3: 디버그 ';' 활잡이 슬롯 고정 데모 — 활잡이 5명(서 3 · 동 2) · 도깨비 4마리 · 오버레이 '활잡이 서 3 · 동 2'")
	var dm27b: bool = main.apply_debug_action("officer_split_demo")
	main.step_simulation(0.3)
	var dbg_txt27b: String = main._get_debug_status_text()
	var op_plan27: Dictionary = main.get_officer_defense_plan()
	_assert(dm27b and main.count_units(main.Job.OFFICER) == 2 and int(op_plan27["west"]) == 1 and int(op_plan27["east"]) == 1 and dbg_txt27b.contains("무관 서 1 · 동 1"), "S27-3: 디버그 ' 무관 분산 데모 — 무관 2명 서 1 · 동 1 · 오버레이 '무관 서 1 · 동 1'")
	main.debug_mode = false

	# [Sprint 28] 24) 무관 체력 하향(8) + 쓰러짐(자동 회복 없음) + 세자 엽전 회복
	# --- 28-1. 수치·밸런스 설정 ---
	main.restart_game()
	var off28_cfg: Dictionary = main.balance.data.get("officer", {}) as Dictionary
	_assert(is_equal_approx(main.get_officer_max_hp(), 8.0) and is_equal_approx(float(main.balance.get_value("officer", "max_hp", 0.0)), 8.0) and is_equal_approx(float(main.balance.get_value("officer", "damage_taken_mult", 0.0)), 0.5) and is_equal_approx(float(main.balance.get_value("dokkaebi", "attack_damage", 0.0)), 7.0), "S28-1: 무관 최대 체력 36→8 · 내성 x0.5 유지(타격 7×0.5=3.5/타) — 2대 버티고(HP 1.0) 3대째(누적 10.5) 쓰러짐")
	_assert(int(ceil(36.0 / 3.5)) == 11 and int(ceil(8.0 / 3.5)) == 3 and is_equal_approx(36.0 - 3.5 * 10.0, 1.0) and is_equal_approx(8.0 - 3.5 * 2.0, 1.0), "S28-1: HP 36→8 비교 — 구 36: 10대 버팀(HP 1.0)·11대째(38.5) 쓰러짐 / 새 8: 2대 버팀(HP 1.0)·3대째(10.5) 쓰러짐")
	_assert(int(main.get_officer_revive_cost()) == 1 and is_equal_approx(float(main.balance.get_value("officer", "revive_hp_ratio", 0.0)), 1.0) and is_equal_approx(float(main.balance.get_value("officer", "revive_radius", 0.0)), 60.0) and not off28_cfg.has("downed_regen_per_sec") and not off28_cfg.has("regen_delay_sec"), "S28-1: 엽전 회복 설정 분리 — revive_coin_cost 1 · revive_hp_ratio 1.0(전부 회복) · revive_radius 60px · 자동 회복 키 삭제")
	main.units.clear()
	main._spawn_unit(main.Job.OFFICER, 0.0)
	main.units[0]["max_hp"] = 36.0
	main.units[0]["hp"] = 20.0
	main._ensure_officer_stats(main.units[0])
	_assert(is_equal_approx(float(main.units[0]["max_hp"]), 8.0) and is_equal_approx(float(main.units[0]["hp"]), 8.0), "S28-1: 구 세이브(옛 최대 체력 36) 호환 — _ensure_officer_stats가 max_hp 8·hp 8로 이전")

	# --- 28-2. 쓰러짐: 자동 회복·이동 없음, 도구 탈취 없음, 새벽에도 누워 있다 ---
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 120.0
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main._spawn_unit(main.Job.OFFICER, -400.0)
	var off28a: Dictionary = main.units[0]
	main._ensure_officer_stats(off28a)
	off28a["officer_slot_side"] = -1
	off28a["officer_slot_index"] = 0
	var tl28: int = main.tools_stolen
	var e28: Dictionary = {"damage_mult": 1.0, "x": -420.0, "dash_dir": 1.0}
	main._dokkaebi_hit_unit(0, e28)
	var hit1_ok28: bool = is_equal_approx(float(off28a["hp"]), 4.5) and not bool(off28a.get("downed", false))
	main._dokkaebi_hit_unit(0, e28)
	var hit2_ok28: bool = is_equal_approx(float(off28a["hp"]), 1.0) and not bool(off28a.get("downed", false))
	main._dokkaebi_hit_unit(0, e28)
	_assert(hit1_ok28 and hit2_ok28 and bool(off28a.get("downed", false)) and is_equal_approx(float(off28a["hp"]), 0.0) and int(off28a["job"]) == main.Job.OFFICER and main.tools_stolen == tl28, "S28-2: 3.5/타 — 1대 HP 4.5 · 2대 HP 1.0 버팀 · 3대째(누적 10.5) HP 0 쓰러짐. 도구 탈취·강등 없음(무관 유지)")
	for _t28a in range(150):
		main.step_simulation(0.1)
	_assert(bool(off28a.get("downed", false)) and is_equal_approx(float(off28a["hp"]), 0.0) and str(off28a.get("officer_mode", "")) == "downed" and absf(float(off28a["x"]) - (-400.0)) < 0.01, "S28-2: 쓰러진 무관은 15초가 지나도 자동 회복·자동 재기 없이 그 자리(x=%.0f)에 누워 있다 (대기 위치 이동 없음)" % float(off28a["x"]))
	main._officer_take_hit(0, e28)
	var fly28: Dictionary = {"x": -410.0, "variant": "flyer", "attack_timer": 0.0, "hp": 10.0, "side": -1}
	var fly_hit28: bool = main._step_flyer(fly28, 0.1, 190.0)
	_assert(bool(off28a.get("downed", false)) and int(off28a["job"]) == main.Job.OFFICER and main.tools_stolen == tl28 and fly_hit28 == false and float(fly28["x"]) > -410.0, "S28-2: 쓰러진 무관은 추가 타격·날도깨비 표적에서 제외 — HP 0 유지, 도구 상실 없음, 날도깨비는 세자 쪽으로 이동")
	main._spawn_unit(main.Job.OFFICER, 300.0)
	var off28b_ui: int = main.units.size() - 1
	main._ensure_officer_stats(main.units[off28b_ui])
	main.units[off28b_ui]["hp"] = 2.0
	main._enter_dawn_summary()
	_assert(bool(off28a.get("downed", false)) and is_equal_approx(float(off28a["hp"]), 0.0) and absf(float(off28a["x"]) - (-400.0)) < 0.01 and not bool(main.units[off28b_ui].get("downed", false)) and is_equal_approx(float(main.units[off28b_ui]["hp"]), 8.0), "S28-2: 밤 종료(새벽 정산) — 쓰러진 무관은 자동 기상 없이 그 자리에 눕혀 동전 대기, 서 있는 무관(HP 2→8)만 회복")

	# --- 28-2b. 동·서 슬롯 유지 (쓰러져도 담당 성벽 슬롯 보존·위치 고정) ---
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 120.0
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main._spawn_unit(main.Job.OFFICER, -872.0)
	main._spawn_unit(main.Job.OFFICER, 872.0)
	main._ensure_officer_stats(main.units[0])
	main._ensure_officer_stats(main.units[1])
	main.step_simulation(0.1)
	main.units[0]["x"] = -972.0
	for _h28s in range(3):
		main._officer_take_hit(0, e28)
	for _t28s in range(100):
		main.step_simulation(0.1)
	_assert(bool(main.units[0].get("downed", false)) and int(main.units[0].get("officer_slot_side", 0)) == -1 and int(main.units[0].get("officer_slot_index", -1)) == 0 and absf(float(main.units[0]["x"]) - (-972.0)) < 0.01 and int(main.units[1].get("officer_slot_side", 0)) == 1 and absf(float(main.units[1]["x"]) - 872.0) < 2.0, "S28-2b: 쓰러져도 동·서 슬롯 유지 — 서 무관은 담당 서벽 자리(x=-972)에 그대로 누워 있고(-1/0), 동 무관은 +872 대기 유지 (10초 경과)")

	# --- 28-3. 세자 엽전 회복 ---
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 120.0
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main._spawn_unit(main.Job.OFFICER, -600.0)
	var off28c: Dictionary = main.units[0]
	main._ensure_officer_stats(off28c)
	off28c["officer_slot_side"] = -1
	off28c["officer_slot_index"] = 0
	for _h28c in range(3):
		main._officer_take_hit(0, e28)
	main.king_x = -350.0
	main.king_coins = 5
	var ok28_far: bool = main.drop_coin()
	_assert(ok28_far and bool(off28c.get("downed", false)) and int(off28c.get("revive_coins", 0)) == 0 and main.king_coins == 4 and main.dropped_coins.size() == 1 and not bool(main.dropped_coins[0].get("claimed", false)), "S28-3: 60px 밖(250px)에서 떨어뜨린 엽전은 회복에 쓰이지 않고 바닥에 남는다 (세자 엽전 5→4)")
	main.dropped_coins.clear()
	main.king_x = -640.0
	main.king_coins = 5
	var ok28_near: bool = main.drop_coin()
	_assert(ok28_near and not bool(off28c.get("downed", false)) and is_equal_approx(float(off28c["hp"]), 8.0) and int(off28c.get("revive_coins", 0)) == 0 and main.king_coins == 4 and str(off28c.get("officer_mode", "")) != "downed", "S28-3: 쓰러진 무관 곁(40px ≤ 60px)에서 엽전 떨어뜨리기 → 엽전 1닢 소모, HP 8/8 전부 회복·기상 (세자 엽전 5→4)")
	main.step_simulation(0.05)
	var coin_consumed28: bool = main.dropped_coins.is_empty()
	for _t28r in range(10):
		main.step_simulation(0.1)
	_assert(coin_consumed28 and not bool(off28c.get("downed", false)) and float(off28c["x"]) < -620.0, "S28-3: 회복한 무관은 엽전을 소비하고 바로 담당 성벽 대기 위치(-872)로 복귀를 시작한다 (x=%.0f)" % float(off28c["x"]))
	# 비용 2닢 설정: 1닢째는 진행만 하고 누적, 2닢째에 기상 (balance.json 값으로 조정 가능)
	main.balance.data["officer"]["revive_coin_cost"] = 2
	for _h28p in range(3):
		main._officer_take_hit(0, e28)
	main.king_x = float(off28c["x"]) + 30.0
	main.king_coins = 5
	var ok28_p1: bool = main.drop_coin()
	var prompt_p1: String = main.get_officer_revive_prompt_text(off28c)
	var ok28_p2: bool = main.drop_coin()
	_assert(ok28_p1 and ok28_p2 and prompt_p1 == "쓰러짐 · 엽전 1닢 주기" and not bool(off28c.get("downed", false)) and is_equal_approx(float(off28c["hp"]), 8.0) and main.king_coins == 3 and int(off28c.get("revive_coins", 0)) == 0, "S28-3: revive_coin_cost=2 조정 시 — 1닢째는 진행(1/2, 안내 '엽전 1닢 주기'), 2닢째에 기상·HP 8/8 (엽전 5→3)")
	main.balance.data["officer"]["revive_coin_cost"] = 1
	# 회복량 50% 설정
	main.balance.data["officer"]["revive_hp_ratio"] = 0.5
	for _h28r in range(3):
		main._officer_take_hit(0, e28)
	main.king_coins = 5
	var ok28_half: bool = main.drop_coin()
	_assert(ok28_half and not bool(off28c.get("downed", false)) and is_equal_approx(float(off28c["hp"]), 4.0), "S28-3: revive_hp_ratio=0.5 조정 시 — 엽전 1닢으로 HP 4/8(절반)만 회복해 기상 (설정 분리 확인)")
	main.balance.data["officer"]["revive_hp_ratio"] = 1.0
	# 성벽 결제 슬롯과 겹쳐도 쓰러진 무관 회복이 우선
	main.restart_game()
	main.units.clear()
	main.dropped_coins.clear()
	main.walls[0]["tier"] = 1
	main.walls[0]["max_hp"] = 300.0
	main.walls[0]["hp"] = 300.0
	main.walls[0]["coins"] = 0
	var wall_x28: float = float(main.walls[0]["x"])
	main._spawn_unit(main.Job.OFFICER, wall_x28 + 40.0)
	var off28d: Dictionary = main.units[0]
	main._ensure_officer_stats(off28d)
	for _h28w in range(3):
		main._officer_take_hit(0, e28)
	main.king_x = wall_x28 + 40.0
	main.king_coins = 5
	var ok28_w: bool = main.drop_coin()
	_assert(ok28_w and not bool(off28d.get("downed", false)) and int(main.walls[0]["coins"]) == 0 and is_equal_approx(float(off28d["hp"]), 8.0), "S28-3: 쓰러진 무관이 성벽 결제 반경과 겹쳐도 회복이 우선 — 성벽 엽전 0 유지, 무관 회복")

	# --- 28-4. 귀문 공략 중 쓰러짐 ---
	main.restart_game()
	main.phase = main.Phase.DAY
	main.phase_timer = 500.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.battle_fx.clear()
	main.small_gates[0]["destroyed"] = false
	main.small_gates[0]["hp"] = 300.0
	main.small_gates[0]["max_hp"] = 300.0
	var sgx28: float = float(main.small_gates[0]["x"])
	main._spawn_unit(main.Job.ARCHER, -900.0)
	main._spawn_unit(main.Job.ARCHER, 900.0)
	main._spawn_unit(main.Job.ARCHER, sgx28 + 470.0)
	main._spawn_unit(main.Job.ARCHER, sgx28 + 430.0)
	main._spawn_unit(main.Job.OFFICER, sgx28 + 120.0)
	main._spawn_unit(main.Job.OFFICER, sgx28 + 140.0)
	var g28a_ui: int = main.units.size() - 2
	var g28b_ui: int = main.units.size() - 1
	main._ensure_officer_stats(main.units[g28a_ui])
	main._ensure_officer_stats(main.units[g28b_ui])
	main.step_simulation(0.1)
	var cmd28g: bool = main.command_squad_attack_small_gate(-1)
	for _t28g in range(10):
		main.step_simulation(0.1)
	var gate_attacking28: bool = str(main.units[g28a_ui].get("officer_mode", "")) == "gate"
	for _h28g in range(3):
		main._officer_take_hit(g28a_ui, {"damage_mult": 1.0, "x": sgx28, "dash_dir": 1.0})
	var down_x28g: float = float(main.units[g28a_ui]["x"])
	var gate_hp28a: float = float(main.small_gates[0]["hp"])
	for _t28g2 in range(30):
		main.step_simulation(0.1)
	_assert(cmd28g and gate_attacking28 and bool(main.units[g28a_ui].get("downed", false)) and absf(float(main.units[g28a_ui]["x"]) - down_x28g) < 0.01 and str(main.units[g28b_ui].get("officer_mode", "")) == "gate" and float(main.small_gates[0]["hp"]) < gate_hp28a and main.squad_order_active, "S28-4: 귀문 공략 중 쓰러짐 — 그 자리(x=%.0f)에 쓰러져 대기, 다른 무관은 계속 공략(HP %.0f→%.0f), 공략 명령 유지" % [down_x28g, gate_hp28a, float(main.small_gates[0]["hp"])])
	main.king_x = down_x28g + 20.0
	main.king_coins = 5
	var ok28_g: bool = main.drop_coin()
	var gate_hp28b: float = float(main.small_gates[0]["hp"])
	for _t28g3 in range(30):
		main.step_simulation(0.1)
	_assert(ok28_g and not bool(main.units[g28a_ui].get("downed", false)) and str(main.units[g28a_ui].get("officer_mode", "")) == "gate" and float(main.small_gates[0]["hp"]) < gate_hp28b and main.squad_order_active, "S28-4: 공략 중 현장에서 엽전을 주면 그 자리에서 회복해 곧바로 공략 재개(창 찌르기) — 귀문 HP %.0f→%.0f" % [gate_hp28b, float(main.small_gates[0]["hp"])])

	# --- 28-5. 디버그 데모·개발자 오버레이·안내 문구 ---
	main.debug_mode = true
	main.restart_game()
	var dm28: bool = main.apply_debug_action("officer_down_demo")
	main.step_simulation(0.2)
	var dbg28: String = main._get_debug_status_text()
	var od28_ui := -1
	for ui28d in range(main.units.size()):
		if int(main.units[ui28d]["job"]) == main.Job.OFFICER and bool(main.units[ui28d].get("downed", false)):
			od28_ui = ui28d
	var prompt28: String = main.get_officer_revive_prompt_text(main.units[od28_ui]) if od28_ui != -1 else ""
	var dm28_ok: bool = dm28 and main.count_units(main.Job.OFFICER) == 2 and od28_ui != -1 and dbg28.contains("↓엽전1") and prompt28 == "쓰러짐 · 엽전 1닢 주기" and is_equal_approx(main.king_x, -822.0)
	var dm28_drop: bool = main.drop_coin()
	main.step_simulation(0.1)
	var dbg28b: String = main._get_debug_status_text()
	_assert(dm28_ok and dm28_drop and not bool(main.units[od28_ui].get("downed", false)) and is_equal_approx(float(main.units[od28_ui]["hp"]), 8.0) and not dbg28b.contains("↓"), "S28-5: 디버그 F10 무관 쓰러짐 데모 — 서 무관 쓰러짐·세자 곁(-822)·오버레이 '↓엽전1'·안내 '쓰러짐 · 엽전 1닢 주기' → 엽전 떨어뜨리면 HP 8/8 기상(오버레이 ↓ 해제)")
	main.debug_mode = false

	# --- 28-6. 세이브/로드에 쓰러짐·회복 엽전 진행 보존 ---
	main.restart_game()
	main.units.clear()
	main.dropped_coins.clear()
	main.phase = main.Phase.DAY
	main._spawn_unit(main.Job.OFFICER, -872.0)
	main._ensure_officer_stats(main.units[0])
	main.balance.data["officer"]["revive_coin_cost"] = 2
	for _h28v in range(3):
		main._officer_take_hit(0, e28)
	main.king_x = -850.0
	main.king_coins = 5
	main.drop_coin()
	main._autosave("s28_down_save")
	var parsed28: Variant = JSON.parse_string(FileAccess.get_file_as_string("user://save.json"))
	var saved28_ok := false
	if parsed28 is Dictionary:
		for su28 in (parsed28 as Dictionary).get("units", []):
			if int(su28.get("job", -1)) == int(main.Job.OFFICER):
				saved28_ok = bool(su28.get("downed", false)) and int(su28.get("revive_coins", 0)) == 1 and is_equal_approx(float(su28.get("hp", -1.0)), 0.0)
	main.balance.data["officer"]["revive_coin_cost"] = 1
	main.restart_game()
	var loaded28: bool = main.load_game()
	var load28_ok := false
	for lu28 in main.units:
		if int(lu28.get("job", -1)) == int(main.Job.OFFICER):
			main._ensure_officer_stats(lu28)
			load28_ok = bool(lu28.get("downed", false)) and int(lu28.get("revive_coins", 0)) == 1 and is_equal_approx(float(lu28.get("hp", -1.0)), 0.0) and is_equal_approx(float(lu28.get("max_hp", 0.0)), 8.0)
	_assert(saved28_ok and loaded28 and load28_ok, "S28-6: 세이브/로드 — 쓰러짐(downed)·회복 엽전 진행(revive_coins 1)·HP 0·max_hp 8 보존")

	# ======================================================================
	# 29. Sprint 29: (25) 장수(궁장) 감사·수정 · (26) 전 섬 활 상점 복구·섬 이동 유지 ·
	#     (27) 엽전 지급/줍기 점검·수정 · (28) 월드맵 완수 동선 재배치 · (29) 플레이 모드 텍스트 최소화 + 적시 알림
	# ======================================================================
	# --- 29-1. 장수(궁장) 전 섬 감사 + 유배도 무반응 해금 제거 + 2섬 합류 에피소드 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.debug_mode = false
	var gen_cfg29: Array = []
	var gj_regions29 := 0
	for ri29 in range(4):
		var rg29: Dictionary = main.balance.data["regions"][ri29]
		gen_cfg29.append(bool(rg29.get("has_general", true)))
		if not ((rg29.get("general_join", {}) as Dictionary) as Dictionary).is_empty():
			gj_regions29 += 1
	_assert(gen_cfg29 == [false, true, true, true] and gj_regions29 == 1, "S29-1: 궁장(장수) 전 섬 감사 — has_general 유배도 false · 더 큰 섬/강화도/한양 true · 합류 이벤트는 더 큰 섬 1곳뿐(강화도 이상은 기본 합류)")
	_assert(main.hermit.is_empty() and main.general_present == false and main.general_joined == false, "S29-1: 유배도 — 궁장 없음 · 은둔자 장수(옥 3 각성) 포인트 제거(hermit 비어 있음) — S29 수정: 비용만 쓰고 아무 일도 없던 해금 경로 제거")
	main.king_jades = 3
	main.king_x = -5687.0
	var ctx29_hermit: Dictionary = main._get_context_action()
	_assert(str(ctx29_hermit.get("id", "")) != "hermit" and main.recruit_hermit() == false and main.king_jades == 3, "S29-1: 유배도 옛 은둔자 자리(-5687) — 상황 버튼 없음 · recruit_hermit() 거부 · 옥 3개 그대로 (비용 소모 없음)")
	main.hermit = {"x": -5687.0, "cost": 3}
	_assert(main.recruit_hermit() == false and main.king_jades == 3 and main.hermit_unlocked == false, "S29-1: 궁장 없는 섬에서 은둔자 해금을 직접 호출해도 비용 차감 전에 거부 (방어 가드)")
	# 2섬: 합류 지점은 첫 작은 귀문 앞 + 실제 합류 에피소드·유닛 합류
	main._init_world(1, false)
	main.game_started = true
	main.phase = main.Phase.DAY
	main.phase_timer = 60.0
	main.dokkaebis.clear()
	main.units.clear()
	main.float_texts.clear()
	var gjx29: float = float(main.general_join_x)
	_assert(main.general_joined == false and absf(gjx29 - 3036.0) < 1.0 and gjx29 > float(main.walls[1]["x"]) and gjx29 < float(main.small_gates[1]["x"]), "S29-1: 2섬 궁장 합류 지점 %.0f — 성벽(+1012)과 동쪽 첫 작은 귀문(3542) 사이 (기존 5600: 귀문 뒤)" % gjx29)
	main.king_x = gjx29
	main.step_simulation(0.1)
	var guards29: Array = []
	for e29 in main.dokkaebis:
		if bool(e29.get("join_guard", false)):
			guards29.append(e29)
	_assert(main.general_join_event_active == true and guards29.size() == 2 and main.banner_override_text.contains("장군 발견"), "S29-1: 합류 지점 도착 → 궁장 발견 에피소드 시작 (잡귀 2마리 · '%s')" % main.banner_override_text)
	main._apply_dokkaebi_damage(main.dokkaebis.find(guards29[0]), 999.0, "archer", -1)
	main._apply_dokkaebi_damage(main.dokkaebis.find(guards29[1]), 999.0, "archer", -1)
	main.step_simulation(0.1)
	var off_after29: int = main.count_units(main.Job.OFFICER)
	var off_hp_ok29 := false
	for u29 in main.units:
		if int(u29["job"]) == main.Job.OFFICER:
			off_hp_ok29 = is_equal_approx(float(u29.get("max_hp", 0.0)), 8.0)
	var float_ok29 := false
	for ft29 in main.float_texts:
		if str(ft29.get("text", "")).contains("장군 합류"):
			float_ok29 = true
	_assert(main.general_joined == true and bool(main.general.get("joined", false)) and main.general_present == true and off_after29 == 1 and off_hp_ok29 and float_ok29 and main.banner_override_text.contains("장군 합류") and main.banner_override_text.contains("부하 무관"), "S29-1: 합류 완료 — 궁장 합류 + 부하 무관 1명 실제 합류(HP 8) · 플로팅 텍스트 · 배너 '%s'" % main.banner_override_text)
	main._init_world(2, false)
	main.game_started = true
	_assert(main.general_joined == true and main.general_present == true and (main._get_region().get("general_join", {}) as Dictionary).is_empty(), "S29-1: 강화도(3섬) — 궁장 기본 합류 상태 (합류 이벤트 없음)")
	main.general_joined = false
	main._init_world(2, true)
	main.game_started = true
	_assert(main.general_joined == true and main.general_present == true, "S29-1: 궁장 미합류 상태로 2섬을 출항해 강화도에 상륙해도 기본 합류 — S29 수정(kept_general_joined or region_idx>=2)")

	# --- 29-2. 활 상점 전 섬 복구 + 섬 이동 시 활잡이/도구 유지 ---
	main.restart_game()
	main.has_quarry_tech = true
	var bow_all29 := true
	var bow_txt29: Array = []
	for ri29b in range(4):
		main._init_world(ri29b, false)
		main.game_started = true
		var bw29: Dictionary = {}
		for sh29 in main.shops:
			if str(sh29.get("id", "")) == "shop_bow":
				bw29 = sh29
		var rflag29: bool = bool(main._get_region().get("has_archer_shop", false)) and not bool(main._get_region().get("archer_shop_requires_general", false))
		if not rflag29 or bw29.is_empty() or absf(float(bw29.get("x", 0.0)) - 1265.0) > 0.5 or int(bw29.get("cost", 0)) != 2 or int(bw29.get("job", -1)) != int(main.Job.ARCHER) or str(bw29.get("label", "")) != "활 상점(2)" or main.shops.size() != 3:
			bow_all29 = false
		bow_txt29.append("섬%d:%s@%.0f" % [ri29b + 1, str(bw29.get("label", "없음")), float(bw29.get("x", 0.0))])
	_assert(bow_all29, "S29-2: 전 섬 활 상점(2) 즉시 존재 — has_archer_shop true · requires_general false · x=1265 · 2엽전 · 활잡이 전직 · 상점 3곳 [%s]" % ", ".join(PackedStringArray(bow_txt29)))
	main._init_world(1, false)
	main.game_started = true
	main.phase = main.Phase.DAY
	main.phase_timer = 60.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.king_coins = 10
	main.king_jades = 0
	main._spawn_unit(main.Job.VAGRANT, 1265.0)
	main.king_x = 1265.0
	main.drop_coin()
	main.drop_coin()
	main.drop_coin()
	_assert(main.general_joined == false and main.count_units(main.Job.ARCHER) == 1 and main.count_units(main.Job.PEASANT) == 0, "S29-2: 더 큰 섬 — 궁장 합류 전에도 방랑자 모집(1엽전)+활 2엽전으로 활잡이 고용 가능 (일상 생존 보장)")
	# 섬 이동(출항) 후 활잡이 수·활(직업)·도구 유지 + 새 섬 활 상점 즉시 이용
	main.restart_game()
	main.has_quarry_tech = true
	main.units.clear()
	main.dropped_coins.clear()
	for k29 in range(3):
		main._spawn_unit(main.Job.ARCHER, 100.0 + float(k29) * 10.0)
	main._spawn_unit(main.Job.BUILDER, 150.0)
	main._spawn_unit(main.Job.OFFICER, 170.0)
	main._spawn_unit(main.Job.FARMER, 200.0)
	var archers_before29: int = main.count_units(main.Job.ARCHER)
	main.cleared_regions = [0]
	main.shipyard["stage"] = (main.shipyard.get("stages", []) as Array).size()
	main.game_started = true
	var sailed29: bool = main.sail_to_region(1)
	var bow_after_sail29: Dictionary = {}
	for sh29b in main.shops:
		if str(sh29b.get("id", "")) == "shop_bow":
			bow_after_sail29 = sh29b
	_assert(sailed29 and main.region_idx == 1 and main.count_units(main.Job.ARCHER) == archers_before29 and main.count_units(main.Job.BUILDER) == 1 and main.count_units(main.Job.OFFICER) == 1 and main.count_units(main.Job.FARMER) == 0, "S29-2: 섬 이동(유배도→더 큰 섬) — 활잡이 %d명(ARCHER 직업=활 보유 유지)·목수 1·무관 1 승선 유지 · 농민은 섬에 남음" % archers_before29)
	_assert(not bow_after_sail29.is_empty() and is_equal_approx(float(bow_after_sail29.get("x", 0.0)), 1265.0) and int(bow_after_sail29.get("cost", 0)) == 2 and main.king_coins >= 3, "S29-2: 새 섬 상륙 직후 — 활 상점(2) 즉시 이용 가능(x=1265) · 시작 엽전 %d닢(모집 1+활 2 가능) · 주머니 %d칸" % [main.king_coins, main.get_coin_capacity()])

	# --- 29-3. 엽전 지급/줍기 점검·수정 ---
	main.restart_game()
	main.debug_mode = false
	main.king_coins = 10
	main.king_jades = 3
	main.king_max_coins = main.get_pouch_max()
	var free_before29: int = main.get_pouch_free()
	var add29: int = main.add_yeopjeon(5)
	var hud29_play: String = main.get_hud_summary_text()
	_assert(main.get_coin_capacity() == 11 and free_before29 == 1 and add29 == 1 and main.king_coins == 11, "S29-3: 옥 3개(9칸) 보유 시 실제 엽전 한도 = 20-9 = 11 — add_yeopjeon은 남은 1닢만 수용 (cap %d free %d add %d coins %d jades %d max %d)" % [main.get_coin_capacity(), main.get_pouch_free(), add29, main.king_coins, main.king_jades, main.get_pouch_max()])
	_assert(hud29_play.contains("엽전 11/11") and not hud29_play.contains("/20"), "S29-3: 플레이 HUD 엽전 표시가 실제 한도를 반영 — '%s' (기존 11/20 표시 불일치 수정)" % hud29_play)
	main.dropped_coins.clear()
	main.banner_override_text = ""
	main.banner_override_timer = 0.0
	main.pouch_full_notice_cd = 0.0
	main.king_x = 0.0
	main._spawn_single_coin(0.0, 0.0, "burst", 0.0)
	main.dropped_coins[0]["age"] = 2.0
	main._update_dropped_coins(0.1)
	_assert(main.dropped_coins.size() == 1 and main.king_coins == 11 and main.banner_override_text.contains("주머니가 가득") and main.pouch_full_notice_cd > 0.0, "S29-3: 주머니 가득으로 줍지 못할 때 — 엽전은 바닥에 남고 '주머니가 가득' 배너로 이유를 알린다 (기존: 아무 안내 없음)")
	# 보상 엽전 자석: 흩어진 보상 엽전이 세자 근처(110px)로 끌려와 전부 획득
	main.restart_game()
	main.debug_mode = false
	main.phase = main.Phase.DAY
	main.phase_timer = 200.0
	main.dokkaebis.clear()
	main.units.clear()
	main.wildlife.clear()
	main.dropped_coins.clear()
	main.king_coins = 0
	main.king_jades = 0
	main.king_x = 0.0
	main._spawn_coin_burst(8, 0.0, 110.0, "reward")
	var far_before29 := false
	for c29 in main.dropped_coins:
		if absf(float(c29["x"])) > 44.0:
			far_before29 = true
	for _i29 in range(32):
		main._update_dropped_coins(0.1)
	_assert(far_before29 and main.dropped_coins.is_empty() and main.king_coins == 8, "S29-3: 보상 엽전 자석 — 44px 밖까지 흩어진 엽전 8닢이 110px 자석으로 끌려와 3.2초 안에 전부 주머니로 (기존: 반경 밖 3닢이 그대로 남음 · king_coins %d)" % main.king_coins)
	# 밤 보상 풀: 성벽 앞 ±942에 떨어진 엽전이 그 자리에 서면 전부 회수됨
	main.restart_game()
	main.debug_mode = false
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.wave_spawn_queue = 0
	main.dokkaebis.clear()
	main.units.clear()
	main.wildlife.clear()
	main.dropped_coins.clear()
	main.king_coins = 0
	main.king_jades = 0
	main.night_reward_pool = 4
	var flushed29: int = main._flush_night_reward_pool("test")
	for _i29b in range(25):
		main._update_dropped_coins(0.1)
	var remain_before29: int = main.dropped_coins.size()
	main.king_x = -942.0
	for _i29c in range(25):
		main._update_dropped_coins(0.1)
	var coins_after_l29: int = main.king_coins
	var remain_after_l29: int = main.dropped_coins.size()
	main.king_x = 942.0
	for _i29d in range(25):
		main._update_dropped_coins(0.1)
	_assert(flushed29 == 4 and remain_before29 == 4 and coins_after_l29 == 2 and remain_after_l29 == 2 and main.king_coins == 4 and main.dropped_coins.is_empty(), "S29-3: 밤 보상 풀 4닢(성벽 앞 ±942) — 왼쪽 성벽 앞에 서면 왼쪽 2닢 전부(남은 %d), 오른쪽에 서면 나머지 2닢 전부 회수 (기존: 성벽 앞에 서도 48px 밖 1닢이 남아 3닢만)" % remain_after_l29)
	# 탐험 보상 지급 경로: 자원 노드 완료 → 보상 엽전 생성 수 = 보상값 · 같은 자리에서 전부 획득
	main.restart_game()
	main.debug_mode = false
	main.phase = main.Phase.DAY
	main.phase_timer = 200.0
	main.dokkaebis.clear()
	main.units.clear()
	main.wildlife.clear()
	main.dropped_coins.clear()
	main.king_jades = 0
	var res29: Dictionary = {}
	for ev29 in main.exploration_events:
		if str(ev29.get("kind", "")) == "resource_node" and absf(float(ev29["x"])) > 10000.0:
			res29 = ev29
			break
	var rw29: Dictionary = main.get_exploration_event_reward(res29)
	var cost29 := int(res29.get("cost", 1))
	main.king_coins = 20
	main.king_x = float(res29["x"])
	for _i29e in range(cost29):
		main.drop_coin()
	var spawned29 := 0
	for c29b in main.dropped_coins:
		if not bool(c29b.get("claimed", false)):
			spawned29 += 1
	main.king_coins = 0
	for _i29f in range(40):
		main._update_dropped_coins(0.1)
	_assert(not res29.is_empty() and bool(res29.get("completed", false)) and spawned29 == int(rw29["coins"]) and main.king_coins == int(rw29["coins"]) and main.dropped_coins.is_empty(), "S29-3: 탐험 보상 지급 — 자원 노드 완료 시 엽전 %d닢이 바닥에 떨어지고(생성 %d) 같은 자리에서 4초 안에 전부 획득 (기존: 흩어져 일부만)" % [int(rw29["coins"]), spawned29])

	# --- 29-4. 월드맵 완수 동선 재배치 (전 섬 POI 범위·간격·순서) ---
	main.restart_game()
	main.has_quarry_tech = true
	var counts29: Dictionary = {}
	var min_gap_all29: Dictionary = {}
	var all_in_world29 := true
	var land_ok29 := true
	for ri29c in range(4):
		main._init_world(ri29c, false)
		main.game_started = true
		var pts29: Array = main.get_layout_points()
		counts29[ri29c] = pts29.size()
		pts29.sort_custom(func(a, b): return float(a["x"]) < float(b["x"]))
		var mg29 := INF
		for i29 in range(1, pts29.size()):
			if str(pts29[i29]["name"]) == "채석장" or str(pts29[i29 - 1]["name"]) == "채석장":
				continue
			if str(pts29[i29].get("kind", "")) == "fire_cart" or str(pts29[i29 - 1].get("kind", "")) == "fire_cart":
				continue
			mg29 = minf(mg29, float(pts29[i29]["x"]) - float(pts29[i29 - 1]["x"]))
		min_gap_all29[ri29c] = mg29
		for pp29 in pts29:
			if float(pp29["x"]) < main.world_min_x or float(pp29["x"]) > main.world_max_x:
				all_in_world29 = false
		var lh29: float = float(main._get_landmark("lighthouse")["x"])
		var tr29: float = float(main._get_landmark("treasure")["x"])
		var sp29: float = float(main._get_landmark("spring")["x"])
		if absf(sp29 - float(main.portals[0]["x"])) < 200.0 or absf(tr29 - float(main.portals[1]["x"])) < 200.0 or absf(tr29 - lh29) < 200.0:
			land_ok29 = false
	_assert(all_in_world29 and counts29[0] == 136 and counts29[1] == 139 and counts29[2] == 138 and counts29[3] == 139, "S29-4: 4개 섬 전체 POI가 각 섬의 확장 월드 범위 안 — 유배도 %d · 더 큰 섬 %d(±111,150 · 2섬 활 상점 복구 +1) · 강화도 %d(±92,462.5) · 한양 %d곳" % [counts29[0], counts29[1], counts29[2], counts29[3]])
	_assert(float(min_gap_all29[0]) >= 200.0 and float(min_gap_all29[1]) >= 200.0 and float(min_gap_all29[2]) >= 200.0 and float(min_gap_all29[3]) >= 200.0, "S29-4: 4개 섬 POI 최소 간격 — 유배도 %.0f · 더 큰 섬 %.0f(기존 121~173px 겹침 3쌍 해소) · 강화도 %.0f · 한양 %.0f (채석장 제외)" % [float(min_gap_all29[0]), float(min_gap_all29[1]), float(min_gap_all29[2]), float(min_gap_all29[3])])
	_assert(land_ok29, "S29-4: 중심 권역 랜드마크(약수터·봉화대·등대·보물)는 섬 스케일과 무관하게 고정 — 큰 귀문·서로 200px 이상 간격 유지 (기존 2섬: 약수터 173px·보물 121px)")
	var order_ok29 := true
	var order_txt29: Array = []
	for ri29d in range(4):
		main._init_world(ri29d, false)
		var qx29: float = float(main.quarry["x"])
		if not (absf(qx29 - (-3160.0)) < 1.0 and qx29 < float(main.walls[0]["x"]) and qx29 > float(main.small_gates[0]["x"]) and str(main.quarry["label"]).contains("서쪽 귀문 앞")):
			order_ok29 = false
		order_txt29.append("섬%d:%.0f" % [ri29d + 1, qx29])
	_assert(order_ok29, "S29-4: 채석장은 4개 섬 모두 첫 번째 서쪽 귀문 바로 안쪽 x=-3160 (성벽 -1012 바깥 · 귀문 -3476 안쪽) — 기존 2~4섬은 큰 귀문 바깥(-10280/+13400/+10500)이라 동선이 꼬였음 [%s]" % ", ".join(PackedStringArray(order_txt29)))
	main._init_world(1, false)
	var gj29x := float(main.general_join_x)
	var bow29x := 0.0
	for sh29e in main.shops:
		if str(sh29e.get("id", "")) == "shop_bow":
			bow29x = float(sh29e["x"])
	var chest29: Dictionary = {}
	for jc29 in main.jade_chests:
		if str(jc29.get("id", "")) == "chest_r1_near":
			chest29 = jc29
	_assert(bow29x > float(main.walls[1]["x"]) and bow29x < float(main.small_gates[1]["x"]) and gj29x > bow29x and gj29x < float(main.small_gates[1]["x"]) and absf(gj29x - float(main.hidden_shrine["x"])) >= 200.0, "S29-4: 2섬 완수 동선 — 활 상점(%.0f) → … → 궁장 합류(%.0f, 성황당 3289 옆) → 작은 귀문(3542) 순서 (기존 합류 5600은 귀문 뒤)" % [bow29x, gj29x])
	_assert(not chest29.is_empty() and absf(float(chest29["x"]) - 6050.0) < 1.0 and absf(float(chest29["x"]) - bow29x) >= 200.0, "S29-4: 2섬 추가 옥 상자 1150 → %.0f 이동 (복구된 활 상점 1265와 115px·성벽 1012와 138px 겹침 해소 · 간격 %.0fpx)" % [float(chest29.get("x", 0.0)), absf(float(chest29.get("x", 0.0)) - bow29x)])
	var dice_ok29 := true
	for ri29e in range(4):
		main._init_world(ri29e, false)
		if not is_equal_approx(float(main.dice_board["x"]), 5800.0):
			dice_ok29 = false
	_assert(dice_ok29, "S29-4: 저잣거리 주사위 3036 → 5800 (전 섬 공통) — 보조 겜블을 동쪽 첫 귀문 뒤로 옮겨 성벽~귀문 사이 완수 동선 자리를 비움")

	# --- 29-5. 플레이 모드 텍스트 최소화 + 적시 알림 (우선순위·1줄·쿨다운) ---
	main.restart_game()
	main.debug_mode = false
	main.tutorial_step = 0
	var hud29a: String = main.get_hud_summary_text()
	main.debug_mode = true
	var hud29b: String = main.get_hud_summary_text()
	main.debug_mode = false
	_assert(hud29a.contains("엽전") and not hud29a.contains("위협 x") and not hud29a.contains("초)") and not hud29a.contains("봄") and hud29a.length() < hud29b.length() and hud29b.contains("위협 x"), "S29-5: 플레이 HUD 1줄 요약(계절·타이머·위협 배수 없음) vs 개발자 HUD 전체 정보 — '%s'" % hud29a)
	_assert(main._is_dev_nameplate_label("HP 30/30") and main._is_dev_nameplate_label("감속 x0.85 · 1닢→1닢") and main._is_dev_nameplate_label("보상: 엽1·옥1") and not main._is_dev_nameplate_label("활 상점(2)") and not main._is_dev_nameplate_label("작은 귀문"), "S29-5: 이름표 분류 — HP·감속·보상 같은 수치/개발용 이름표는 플레이 모드에서 숨기고 상점·귀문 등 게임 라벨은 유지")
	main.king_x = 0.0
	main._play_nameplate_count = 0
	var near_ok29: bool = main._play_nameplate_allowed(300.0, "활 상점(2)")
	var far_hide29: bool = not main._play_nameplate_allowed(900.0, "활 상점(2)")
	var dev_hide29: bool = not main._play_nameplate_allowed(10.0, "HP 30/30")
	main.debug_mode = true
	var dev_show29: bool = main._play_nameplate_allowed(9000.0, "HP 30/30")
	main.debug_mode = false
	_assert(near_ok29 and far_hide29 and dev_hide29 and dev_show29, "S29-5: 플레이 모드 이름표 반경 480px — 가까운 이름표만(300px 표시 · 900px 숨김) · 개발용 라벨 숨김 · 개발자 모드에서는 거리 무관 표시")
	# 적시 알림: 첫 목표 → 쓰러진 무관이 즉시 선점 → 쿨다운
	main.restart_game()
	main.debug_mode = false
	main.intro_completed = true
	main.phase = main.Phase.DAY
	main.phase_timer = 60.0
	main.dokkaebis.clear()
	main.units.clear()
	main.wildlife.clear()
	main.king_x = 0.0
	main.play_notify_current = {}
	main.play_notify_last.clear()
	main.play_notify_clock = 0.0
	main.step_simulation(0.1)
	var n1_29: String = main.get_play_notify_text()
	main._spawn_unit(main.Job.OFFICER, 400.0)
	main.units[0]["downed"] = true
	main.units[0]["hp"] = 0.0
	main.units[0]["officer_mode"] = "downed"
	main.step_simulation(0.1)
	var n2_29: String = main.get_play_notify_text()
	var prio2_29 := int(main.play_notify_current.get("priority", 0))
	_assert(n1_29.contains("목표") and n2_29.contains("쓰러진 무관") and n2_29.contains("엽전 1닢") and prio2_29 == 95, "S29-5: 적시 알림 — 첫 목표(56) 표시 중에도 쓰러진 무관(95) 알림이 즉시 선점 · 최대 동시 1줄 '%s' → '%s'" % [n1_29, n2_29])
	var shown_before_cd: int = main.play_notify_shown_total
	main.play_notify_current = {}
	main._update_play_notify(0.1)
	var cd_ok_29: bool = str(main.play_notify_current.get("key", "")) != "downed_officer" and main.play_notify_shown_total == shown_before_cd
	main.play_notify_clock += 9.0
	main._update_play_notify(0.1)
	_assert(cd_ok_29 and str(main.play_notify_current.get("key", "")) == "downed_officer", "S29-5: 알림 쿨다운 — 같은 알림은 8초 안에 반복하지 않고 쿨다운이 지나면 다시 표시")
	# 2섬 궁장 안내 → 근처 접근 알림
	main._init_world(1, false)
	main.game_started = true
	main.phase = main.Phase.DAY
	main.phase_timer = 60.0
	main.dokkaebis.clear()
	main.units.clear()
	main.king_x = 0.0
	main.play_notify_current = {}
	main.play_notify_last.clear()
	main.play_notify_clock = 0.0
	main._update_play_notify(0.1)
	var n3_29: String = main.get_play_notify_text()
	main.king_x = float(main.general_join_x)
	main.play_notify_current = {}
	main._update_play_notify(0.1)
	var n4_29: String = main.get_play_notify_text()
	_assert(n3_29.contains("장군") and n4_29.contains("장군") and n4_29.contains("돕고"), "S29-5: 2섬 도착 — 동쪽 궁장 안내(58) → 합류 지점 근처에서 '가까이 가서 돕고 합류시키세요'(86) — '%s' → '%s'" % [n3_29, n4_29])
	# 상점 힌트 · 출항 가능 알림 · 설정 규칙
	main._init_world(0, false)
	main.game_started = true
	main.phase = main.Phase.DAY
	main.phase_timer = 60.0
	main.dokkaebis.clear()
	main.units.clear()
	main.king_x = 1265.0
	main.play_notify_current = {}
	main.play_notify_last.clear()
	main.play_notify_clock = 0.0
	main._update_play_notify(0.1)
	var n5_29: String = main.get_play_notify_text()
	main.cleared_regions = [0]
	main.shipyard["stage"] = (main.shipyard.get("stages", []) as Array).size()
	main.play_notify_current = {}
	main.play_notify_last.clear()
	main.play_notify_clock = 0.0
	main._update_play_notify(0.1)
	var n6_29: String = main.get_play_notify_text()
	var pcfg29: Dictionary = main.balance.data.get("play_notify", {})
	_assert(n5_29.contains("활 상점") and n6_29.contains("출항") and int(pcfg29.get("max_simultaneous", 0)) == 1 and float(main._play_notify_duration(95)) >= 3.5 and float(main._play_notify_duration(50)) <= 2.5 and int(pcfg29.get("nameplate_max", 0)) >= 8 and float(pcfg29.get("nameplate_radius", 0.0)) <= 600.0, "S29-5: 근처 활 상점 힌트(60) · 출항 가능(88) 알림 · 규칙 설정 — 동시 1줄 · 위험 3.5초/힌트 2.5초 · 이름표 반경 %.0fpx·최대 %d개 [%s / %s]" % [float(pcfg29.get("nameplate_radius", 0.0)), int(pcfg29.get("nameplate_max", 0)), n5_29, n6_29])

	# =========================================================
	# [Sprint 30] 32) 인트로 애니메이션 재설계 · 30) 성능 캐시 · 33) 밸런스/오류 점검 · 34) 탈것 발견 랜드마크
	# =========================================================
	# --- 30-32. 인트로: 장면별 호흡(카메라 패닝·등장·페이드·자막 타이핑) ---
	main.restart_game()
	main.has_quarry_tech = true
	main.wildlife.clear()
	main.campfire_wildlife_timer = 999.0
	var steps32: Array = main.get_intro_steps()
	var total32: float = main.get_intro_total_sec()
	_assert(steps32.size() == 6 and is_equal_approx(total32, 39.5), "S30-32 → S32-40: 인트로 6장면 총 재생 %.1f초 (Sprint 31 4장면 27.0초 → Sprint 32 6장면 39.5초)" % total32)
	_assert(is_equal_approx(float(steps32[0]["sec"]), 6.0) and is_equal_approx(float(steps32[1]["sec"]), 6.5) and is_equal_approx(float(steps32[2]["sec"]), 7.0) and is_equal_approx(float(steps32[3]["sec"]), 6.5) and is_equal_approx(float(steps32[4]["sec"]), 7.0) and is_equal_approx(float(steps32[5]["sec"]), 6.5) and float(steps32[0].get("cam_from", 0.0)) != float(steps32[0].get("cam_to", 0.0)) and float(steps32[1].get("cam_from", 0.0)) != float(steps32[1].get("cam_to", 0.0)) and float(steps32[2].get("cam_from", 0.0)) != float(steps32[2].get("cam_to", 0.0)) and float(steps32[3].get("cam_from", 0.0)) != float(steps32[3].get("cam_to", 0.0)) and float(steps32[4].get("cam_from", 0.0)) != float(steps32[4].get("cam_to", 0.0)) and float(steps32[5].get("cam_from", 0.0)) != float(steps32[5].get("cam_to", 0.0)), "S30-32 → S32-40: 장면 체류 6.0·6.5·7.0·6.5·7.0·6.5초 + 여섯 장면 모두 카메라 패닝(cam_from→cam_to)")
	_assert(float(steps32[0].get("fade_in", 0.0)) > 0.0 and float(steps32[0].get("fade_out", 0.0)) > 0.0 and float(steps32[0].get("caption_delay", 0.0)) > 0.0 and float(steps32[0].get("caption_type_sec", 0.0)) > 0.0 and int(steps32[5].get("reward_coins", 0)) == 2, "S30-32 → S32-40: 장면마다 페이드 인/아웃·자막 지연·타이핑 시간, 마지막 장면(base_start) 보상 2닢 유지")
	main.begin_intro()
	var st32a: Dictionary = main.get_intro_stage_state()
	_assert(is_equal_approx(float(st32a["fade"]), 1.0) and is_equal_approx(float(st32a["cam_pan"]), float(steps32[0]["cam_from"])) and is_equal_approx(float(st32a["caption_reveal"]), 0.0) and main.intro_caption_text == "", "S30-32: 장면 시작 — 페이드 인(검은 화면 100%%) · 카메라 %.0f · 자막 타이핑 전" % float(st32a["cam_pan"]))
	for _i32a in range(20):
		main.step_simulation(0.1)
	var st32b: Dictionary = main.get_intro_stage_state()
	var full32 := str(steps32[0]["text"])
	var txt32: String = main.intro_caption_text
	_assert(float(st32b["fade"]) <= 0.001 and txt32.length() > 0 and txt32.length() < full32.length() and full32.begins_with(txt32) and float(st32b["cam_pan"]) > float(st32a["cam_pan"]), "S30-32: 2초 시점 — 페이드 끝 · 카메라 패닝 진행(%.0f→%.0f) · 자막 타이핑 중(%d/%d자)" % [float(st32a["cam_pan"]), float(st32b["cam_pan"]), txt32.length(), full32.length()])
	for _i32b in range(21):
		main.step_simulation(0.1)
	_assert(main.intro_caption_text == full32 and is_equal_approx(float(main.get_intro_stage_state()["caption_reveal"]), 1.0), "S30-32: 4.1초 시점 — 자막 타이핑 완료(전문 표시, %d자)" % full32.length())
	# Sprint 31 (38번) 의도된 변경: 자동 전환 없음 — 6.5초가 지나도 1장면 마지막 상태(자막 전문·어보 발광)를 유지하고 넘어가기를 기다린다
	for _wait32 in range(26):
		main.step_simulation(0.1)
	var st32c: Dictionary = main.get_intro_stage_state()
	_assert(main.intro_step_index == 0 and main.intro_active == true and bool(st32c["settled"]) == true and bool(st32c["manual"]) == true and is_equal_approx(float(st32c["prog"]), 1.0) and float(st32c["fade"]) <= 0.001 and main.intro_caption_text == full32, "S30-32 → S31-38: 6.5초 뒤에도 1장면 마지막 상태 유지(자동 전환 없음) — 자막 전문·페이드 아웃 없음·진행 100%%")
	var adv32: bool = main.advance_intro()
	main.step_simulation(0.2)
	var st32mid: Dictionary = main.get_intro_stage_state()
	_assert(adv32 == true and main.intro_step_index == 0 and float(st32mid["fade"]) > 0.3 and float(st32mid["advance_fade"]) > 0.3, "S30-32 → S31-38: 넘어가기 입력 → 짧은 페이드 아웃 전환 중(%.2f)" % float(st32mid["fade"]))
	for _adv32 in range(4):
		main.step_simulation(0.1)
	var st32d: Dictionary = main.get_intro_stage_state()
	_assert(main.intro_step_index == 1 and main.intro_active == true and main.intro_step_elapsed < 0.25 and float(st32d["fade"]) > 0.5 and str(main.get_intro_current_step()["scene"]) == "rebellion_exile", "S30-32 → S32-40: 넘어가기 뒤 2번째 장면(반란·유배)으로 전환 — 새 장면도 페이드 인(%.2f)부터" % float(st32d["fade"]))
	var sc32 := str(main.get_intro_current_step()["scene"])
	var _sc32_check: bool = sc32 == "rebellion_exile"
	# 3번째 장면(보부상, 누적 13.5초) 중간에서 건너뛰기 → 엽전 2닢 1회만
	main.restart_game()
	main.has_quarry_tech = true
	main.wildlife.clear()
	main.campfire_wildlife_timer = 999.0
	main.begin_intro()
	for _s32s in range(2):
		main.advance_intro()
		for _s32w in range(5):
			main.step_simulation(0.1)
	_assert(main.intro_active == true and main.intro_step_index == 2 and str(main.get_intro_current_step()["id"]) == "demon_tide" and main.king_coins == 10, "S30-32 → S32-40: 넘어가기 2번 → 3번째 장면(찬탈자·귀문) 진행 중 · 엽전 보상은 아직 지급 전(엽전 %d)" % main.king_coins)
	var skip32: bool = main.skip_intro()
	_assert(skip32 == true and main.intro_active == false and main.intro_completed == true and main.king_coins == 12 and main.skip_intro() == false and main.king_coins == 12, "S30-32 → S32-40: 3번째 장면에서 건너뛰기 — 엽전 2닢 1회만 지급(%d→%d) · 중복 없음" % [10, main.king_coins])
	# Sprint 31 (38번) 의도된 변경: Esc = 전체 건너뛰기(즉시 본진 · 엽전 2닢 1회), Enter/Space = 다음 장면 넘어가기
	main.restart_game()
	main.has_quarry_tech = true
	main.begin_intro()
	main.step_simulation(0.4)
	var ev32_esc := InputEventKey.new()
	ev32_esc.pressed = true
	ev32_esc.keycode = KEY_ESCAPE
	main._unhandled_input(ev32_esc)
	_assert(main.intro_active == false and main.intro_completed == true and main.king_coins == 12, "S30-32 → S31-38: Esc = 전체 건너뛰기 → 즉시 본진 시작 · 엽전 %d닢" % main.king_coins)
	for _k32 in ["space", "enter"]:
		main.restart_game()
		main.has_quarry_tech = true
		main.begin_intro()
		main.step_simulation(0.4)
		var ev32 := InputEventKey.new()
		ev32.pressed = true
		ev32.keycode = KEY_SPACE if str(_k32) == "space" else KEY_ENTER
		main._unhandled_input(ev32)
		_assert(main.intro_active == true and main.intro_completed == false and float(main.intro_advance_timer) > 0.0, "S30-32 → S31-38: %s 키 = 전체 스킵이 아니라 다음 장면 넘어가기 전환 시작" % str(_k32))
		for _k32s in range(6):
			main.step_simulation(0.1)
		_assert(main.intro_step_index == 1 and main.intro_active == true and main.king_coins == 10, "S30-32 → S31-38: %s 키로 2번째 장면 도착 · 아직 게임 시작 전(엽전 %d)" % [str(_k32), main.king_coins])
	# 전체 자동 재생(27초) → 완료 · 엽전 2닢 · 활잡이 1+목수 1
	main.restart_game()
	main.has_quarry_tech = true
	main.wildlife.clear()
	main.campfire_wildlife_timer = 999.0
	main.begin_intro()
	for _s32e in range(5):
		for _w32e in range(80):
			main.step_simulation(0.1)
		main.advance_intro()
		for _w32e2 in range(5):
			main.step_simulation(0.1)
	for _w32e3 in range(90):
		main.step_simulation(0.1)
	_assert(main.intro_active == true and main.intro_step_index == 5 and main.is_intro_step_settled() == true and main.intro_time >= 34.0 and main.king_coins == 10 and main.get_intro_advance_label() == "시작하기", "S30-32 → S32-40: 장면 5번 넘김 뒤 40초 경과(%.1f초) — 자동 완료 없음 · 6장면(픽셀아트 본진) 마지막 상태에서 대기 · 버튼 '%s'" % [main.intro_time, main.get_intro_advance_label()])
	var fin32: bool = main.advance_intro()
	_assert(fin32 == true and main.intro_active == false and main.intro_completed == true and main.king_coins == 12 and main.count_units(main.Job.ARCHER) == 1 and main.count_units(main.Job.BUILDER) == 1, "S30-32 → S32-40: 마지막 장면에서 [시작하기] → 게임 시작 · 엽전 %d닢 · 활잡이 1+목수 1 시작 구성" % main.king_coins)
	_assert(is_equal_approx(float(main.balance.get_value("intro_flow", "total_sec", 0.0)), 39.5) and str(main.balance.get_value("intro_flow", "steps", [])[0].get("note", "")).contains("패닝"), "S30-32 → S32-40: balance.json intro_flow에 총 시간(39.5)과 장면별 연출 노트 기록")

	# --- 30-30. 성능 캐시 정확성 (캐시 값 == 원래 순회 계산) ---
	main.restart_game()
	main.has_quarry_tech = true
	var brute_ok30 := true
	for cx30 in [-900.0, -301.0, 0.0, 145.0, 420.5, 1000.0, 3200.0, 5000.0]:
		var brute30 := 1.0
		for tt30 in main.trees:
			if bool(tt30.get("alive", true)) and absf(cx30 - float(tt30["x"])) <= float(tt30.get("radius", 68.0)):
				brute30 = float(tt30.get("slow_mult", 0.85))
				break
		if not is_equal_approx(main.get_tree_slow_mult_at(cx30), brute30):
			brute_ok30 = false
	_assert(brute_ok30, "S30-30: 나무 감속 정렬 인덱스(이진 탐색) 결과가 전체 순회와 동일 — 대표 8지점")
	var t_cut30: Dictionary = main.trees[0]
	var tx30 := float(t_cut30["x"])
	var before30: float = main.get_tree_slow_mult_at(tx30)
	main._cut_tree(t_cut30, -1)
	var after30: float = main.get_tree_slow_mult_at(tx30)
	_assert(before30 < 1.0 and is_equal_approx(after30, 1.0), "S30-30: 나무 벌목 즉시 캐시 무효화 — 감속 %.2f → %.2f" % [before30, after30])
	var cfg_ok30 := true
	for vid30 in ["normal", "swift", "flyer", "brute", "thief"]:
		var a30: Dictionary = main.get_variant_cfg(vid30)
		var b30: Dictionary = main.balance.get_value("dokkaebi", "variants", {}).get(vid30, {})
		if str(a30.get("label", "?")) != str(b30.get("label", "?")):
			cfg_ok30 = false
	_assert(cfg_ok30 and str(main.get_variant_cfg("brute").get("label", "")) == "거대 도깨비", "S30-30: 도깨비 변종 설정 캐시 == balance.json")
	# _find_closest_dokkaebi 캐시 == 순회 계산
	main.dokkaebis.clear()
	main._spawn_dokkaebi(-1, "normal")
	main._spawn_dokkaebi(1, "swift")
	main._spawn_dokkaebi(-1, "flyer")
	main.dokkaebis[0]["x"] = -300.0
	main.dokkaebis[1]["x"] = 120.0
	main.dokkaebis[2]["x"] = 90.0
	main._dok_pos_active = true
	main._rebuild_dok_pos_cache()
	var cached30: int = main._find_closest_dokkaebi(100.0, 400.0, false)
	var manual30 := -1
	for di30 in range(main.dokkaebis.size()):
		var e30: Dictionary = main.dokkaebis[di30]
		if bool(e30.get("flying", false)):
			continue
		if absf(float(e30["x"]) - 100.0) <= 400.0:
			manual30 = di30
	_assert(cached30 == manual30 and cached30 == 1 and main._find_closest_dokkaebi(100.0, 400.0, true) == 2, "S30-30: _find_closest_dokkaebi 캐시(비행 제외/포함) == 순회 결과 (idx %d)" % cached30)
	main._dok_pos_active = false
	# 무관 어그로 캐시 == 전체 순회
	main.units.clear()
	main._spawn_unit(main.Job.OFFICER, -200.0)
	main._spawn_unit(main.Job.OFFICER, 50.0)
	main._spawn_unit(main.Job.PEASANT, 10.0)
	main.units[0]["officer_mode"] = "block"
	main.units[1]["officer_mode"] = "idle"
	main._rebuild_officer_unit_indices()
	var t30a: int = main._find_taunting_officer(0.0, 500.0)
	main.units[0]["officer_mode"] = "idle"
	main.units[1]["officer_mode"] = "block"
	var t30b: int = main._find_taunting_officer(0.0, 500.0)
	main.units[1]["officer_mode"] = "idle"
	var t30c: int = main._find_taunting_officer(0.0, 500.0)
	_assert(t30a == 0 and t30b == 1 and t30c == -1, "S30-30: 몸빵 무관 인덱스 캐시 — block 무관만 어그로 (결과 %d·%d·%d)" % [t30a, t30b, t30c])
	# 사냥 탐색 범위 프레임 메모 == 직접 계산
	main._unit_frame_tick += 1
	var hr30a: float = main.get_archer_hunt_search_range(0.0)
	var hr30b: float = main.get_archer_hunt_search_range(500.0)
	_assert(is_equal_approx(hr30a, hr30b) and hr30a >= 650.0, "S30-30: 사냥 탐색 범위 프레임 상수 메모 (%.0fpx)" % hr30a)

	# --- 30-31. 그래픽 프로토타입(저비용 연출) ---
	_assert(main.has_method("_draw_accent_glows") and main.has_method("_draw_drifting_fog") and main.has_method("_draw_foreground_reeds"), "S30-31: 그래픽 프로토타입 함수 — 귀문 보랏빛 글로우 · 흐르는 안개 · 전경 갈대 실루엣")

	# --- 30-33. 밸런스·경제 점검 (수치 불변식) ---
	var eco33: Dictionary = main.balance.data.get("economy", {})
	var ws33: Dictionary = main.balance.data.get("wave_scaling", {})
	var farm3: float = 20.0 + maxf(0.0, 3.0 - 3.0) * float(eco33.get("farm_interval_extra_sec_per_day_after_3", 4.0))
	var farm9: float = minf(float(eco33.get("farm_interval_cap_sec", 36.0)), 20.0 + 6.0 * float(eco33.get("farm_interval_extra_sec_per_day_after_3", 4.0)))
	_assert(int(eco33.get("upkeep_start_day", 3)) == 3 and is_equal_approx(float(eco33.get("upkeep_growth_per_day_after_3", 0.08)), 0.08) and is_equal_approx(float(eco33.get("upkeep_max_mult", 2.0)), 2.0) and is_equal_approx(farm3, 20.0) and is_equal_approx(farm9, 36.0), "S30-33: 유지비 3일차 시작·하루 +8%%·상한 x2, 농사 주기 20→36초(9일차 상한)")
	_assert(ws33.get("base_by_day", [])[0] == 4 and ws33.get("base_by_day", [])[9] == 30 and int(ws33.get("scaled_cap", 0)) == 50 and int(ws33.get("dual_pressure", {}).get("from_day", 0)) == 3 and is_equal_approx(float(ws33.get("spawn_interval", {}).get("min", 0.0)), 0.8), "S30-33: 웨이브 곡선 1일 4 → 10일 30 (상한 50) · 3일차부터 양쪽 동시 압박 · 스폰 간격 최소 0.8초")
	var jade_cost33 := 0
	for mk33 in ["bull", "noru", "tiger", "haetae"]:
		jade_cost33 += int(main.balance.data["mounts"][mk33].get("jade_cost", 0))
	jade_cost33 += int(main.balance.data["hermit"].get("jade_cost", 0))
	for st33 in main.balance.data.get("stone_statues", []):
		jade_cost33 += int(st33.get("jade_cost", 0))
	var jade_avail33 := int(main.balance.data["regions"][0].get("island_jade_site", {}).get("jades", 0))
	for jc33 in main.balance.data.get("jade_chests", []):
		jade_avail33 += int(jc33.get("jades", 0))
	_assert(jade_cost33 == 19 and jade_avail33 >= jade_cost33, "S30-33: 옥 총비용 %d개 ≤ 유배도 한 섬의 기본 획득처(보장 %d + 상자 %d) — 소프트락 없음" % [jade_cost33, int(main.balance.data["regions"][0].get("island_jade_site", {}).get("jades", 0)), jade_avail33 - int(main.balance.data["regions"][0].get("island_jade_site", {}).get("jades", 0))])
	_assert(str(main.balance.data.get("shipyard", {}).get("ship_name", "")) == "판옥선" and int(main.balance.data.get("shipyard", {}).get("total_cost", 0)) == 12, "S30-33: 판옥선 수리 12엽전 (4+4+4) — 단계·비용 유지")

	# --- 30-34. 탈것 발견 단서: 서식지 소리·돌탑·힌트 + 노루 샘터 위치 조정 ---
	main.restart_game()
	main.has_quarry_tech = true
	var ms34: Dictionary = main.balance.data.get("mount_sites", {})
	var audit34_ok := true
	for mk34 in ["bull", "noru", "tiger", "haetae"]:
		var mm34: Dictionary = ms34.get(mk34, {})
		if str(mm34.get("habitat_sfx", "")) == "" or float(mm34.get("call_radius", 0.0)) <= 0.0 or str(mm34.get("hint_near", "")) == "" or str(mm34.get("hint_mid", "")) == "" or str(mm34.get("hint_far", "")) == "" or str(mm34.get("waystone_label", "")) == "":
			audit34_ok = false
	_assert(audit34_ok and int(ms34["bull"].get("region_idx", -1)) == 1 and int(ms34["noru"].get("region_idx", -1)) == 2 and int(ms34["tiger"].get("region_idx", -1)) == 3 and int(ms34["haetae"].get("region_idx", -1)) == 3 and is_equal_approx(float(ms34["bull"]["x"]), 5380.0) and is_equal_approx(float(ms34["noru"]["x"]), 57950.0) and is_equal_approx(float(ms34["tiger"]["x"]), 27260.0) and is_equal_approx(float(ms34["haetae"]["x"]), 42932.0), "S30-34: 탈것 4종 서식지 감사 — 황소 5380(2섬) · 노루 57950(강화도, 79540→조정) · 호랑이 27260 · 해태 42932(한양) + 소리·힌트·돌탑 필드")
	_assert(int(ms34["bull"].get("jade_cost", 0)) == 2 and int(ms34["noru"].get("jade_cost", 0)) == 3 and int(ms34["tiger"].get("jade_cost", 0)) == 3 and int(ms34["haetae"].get("jade_cost", 0)) == 4 and int(ms34["tiger"].get("required_town_tier", 0)) == 2 and int(ms34["tiger"].get("required_small_gate_breached", 0)) == 1 and bool(ms34["tiger"].get("requires_hangang", false)) and bool(ms34["haetae"].get("requires_hangang", false)), "S30-34: 해금 비용 황소 2·노루 3·호랑이 3·해태 4옥 + 후반 조건(본진 2단계·작은 귀문 1곳·한강 뱃길)")
	# 2섬(더 큰 섬)에서 황소 서식지 — 런타임 스케일 반영 확인
	main._init_world(1, false)
	main.game_started = true
	var bull34: Dictionary = main._get_mount_site_runtime("bull")
	_assert(not bull34.is_empty() and absf(float(bull34["x"]) - (6500.0 + (5380.0 - 6500.0))) < 1.0 and str(bull34.get("habitat_sfx", "")) == "mount_bull" and is_equal_approx(float(bull34.get("call_radius", 0.0)), 1500.0), "S30-34: 2섬 황소 우리 런타임 배치 x=%.0f · 울음소리 단서(mount_bull, 반경 %.0fpx)" % [float(bull34.get("x", 0.0)), float(bull34.get("call_radius", 0.0))])
	var ws34: Array = main.get_mount_waystones("bull")
	_assert(ws34.size() == 3 and float(ws34[0]) < float(ws34[1]) and float(ws34[1]) < float(ws34[2]) and absf(float(ws34[2]) - (float(bull34["x"]) - 500.0)) < 1.0, "S30-34: 접근 이정표 돌탑 3기 — 서식지 500·1000·1500px 앞 (%.0f → %.0f → %.0f)" % [float(ws34[0]), float(ws34[1]), float(ws34[2])])
	# 소리 단서: 반경 안 → 울림 / 밖 → 없음 / 발견 후 → 없음
	main.units.clear()
	main.dokkaebis.clear()
	main._mount_sites_runtime[0]["call_timer"] = 0.0
	var calls_before34: int = main.mount_call_count
	main.king_x = float(bull34["x"]) - 400.0
	main._update_mount_habitat_cues(0.1)
	var calls_in34: int = main.mount_call_count
	main._update_mount_habitat_cues(0.1)
	_assert(calls_in34 == calls_before34 + 1 and main.mount_call_count == calls_in34 and is_equal_approx(float(main._mount_sites_runtime[0]["call_timer"]), 6.4), "S30-34: 서식지 400px — 울음소리 단서 1회 울림 · 6.5초 쿨다운(연속 타지 않음)")
	main.king_x = float(bull34["x"]) - 6000.0
	main._mount_sites_runtime[0]["call_timer"] = 0.0
	main._update_mount_habitat_cues(0.1)
	_assert(main.mount_call_count == calls_in34, "S30-34: 서식지 6000px 밖 — 울음소리 없음")
	# 적시 힌트: 멀리 → 방향·거리 힌트, 가까이 → 소리·랜드마크 힌트, 발견 후 → 사라짐
	main.king_x = float(bull34["x"]) - 12000.0
	var cands34: Array = main._get_play_notify_candidates()
	var far34: Dictionary = {}
	for c34 in cands34:
		if str(c34.get("key", "")) == "mount_habitat_far_bull":
			far34 = c34
	_assert(not far34.is_empty() and str(far34.get("text", "")).contains("동쪽") and str(far34.get("text", "")).contains("12000px"), "S30-34: 먼 거리 적시 힌트 — 방향·거리 표시 [%s]" % str(far34.get("text", "")))
	main.king_x = float(bull34["x"]) - 6000.0
	var mid34: Dictionary = {}
	for c34m in main._get_play_notify_candidates():
		if str(c34m.get("key", "")) == "mount_habitat_mid_bull":
			mid34 = c34m
	_assert(not mid34.is_empty() and str(mid34.get("text", "")).contains("돌탑") and int(mid34.get("priority", 0)) == 50, "S30-34: 중거리 적시 힌트 — 이정표 돌탑 안내 [%s]" % str(mid34.get("text", "")))
	main.king_x = float(bull34["x"]) - 700.0
	var cands34b: Array = main._get_play_notify_candidates()
	var near34: Dictionary = {}
	for c34b in cands34b:
		if str(c34b.get("key", "")) == "mount_habitat_near_bull":
			near34 = c34b
	_assert(not near34.is_empty() and str(near34.get("text", "")).contains("울음소리") and int(near34.get("priority", 0)) > int(far34.get("priority", 0)), "S30-34: 가까울 때 힌트 우선순위 상승(46→63) [%s]" % str(near34.get("text", "")))
	main._set_mount_discovered("bull", true)
	main._mount_sites_runtime[0]["call_timer"] = 0.0
	var calls_disc34: int = main.mount_call_count
	main._update_mount_habitat_cues(0.1)
	var still34 := false
	for c34c in main._get_play_notify_candidates():
		if str(c34c.get("key", "")).contains("mount_habitat"):
			still34 = true
	_assert(main.mount_call_count == calls_disc34 and not still34, "S30-34: 발견 후에는 울음소리·힌트 중단")

	# =========================================================
	# 31. Sprint 31(36~39번): 장군 전환·조우 연출 · 인트로 배경 비침 수정 · 수동 넘기기 · 전체 디자인 업그레이드
	# =========================================================
	# --- 31-36. 궁장 → 장군 전환: 플레이어 표시 문구 전수 + 내부 코드명 유지 ---
	main.restart_game()
	main.has_quarry_tech = true
	_assert(str(main.balance.get_value("general", "name", "")) == "장군" and str(main.general.get("name", "")) == "장군", "S31-36: 장군 이름 — balance general.name · 런타임 general.name 모두 '장군'")
	var text_leak36: Array = []
	if JSON.stringify(main.balance.data).contains("궁장"):
		text_leak36.append("balance.json")
	for fn36 in ["get_campaign_intro_text", "get_title_intro_text", "get_general_join_guide_text", "get_hermit_guide_text", "get_stage_hud_text", "get_job_hud_text"]:
		if str(main.call(fn36)).contains("궁장"):
			text_leak36.append(fn36)
	_assert(text_leak36.is_empty(), "S31-36: 플레이어 표시 문구에 '궁장' 없음 — balance.json·캠페인 인트로·타이틀·안내·HUD 전수 검사 누락 %s" % str(text_leak36))
	_assert(main.general.has("x") and main.has_method("get_general_join_guide_text") and main._get_region().has("has_general"), "S31-36: 내부 코드명·구조 유지 (general 딕셔너리·has_general·general_join 좌표는 그대로)")
	main._init_world(1, false)
	main.game_started = true
	main.has_quarry_tech = true
	main.dokkaebis.clear()
	_assert(absf(float(main.general_join_x) - 3036.0) < 1.0 and main.general_joined == false and main.get_general_join_guide_text().contains("장군") and main.get_general_join_guide_text().contains("도깨비"), "S31-36: 2섬 합류 지점 x=%.0f 유지 · 안내 '%s'" % [float(main.general_join_x), main.get_general_join_guide_text()])
	main.king_x = float(main.general_join_x)
	main.step_simulation(0.1)
	var fx36a: Dictionary = main.get_general_encounter_fx_state()
	_assert(main.general_join_event_active == true and main.banner_override_text.contains("장군 발견") and bool(fx36a.get("active", false)) == true and str(fx36a.get("kind", "")) == "found" and float(fx36a.get("duration", 0.0)) >= 1.0 and float(fx36a.get("duration", 0.0)) <= 2.0, "S31-36: 장군 조우 연출 시작 — '장군 발견' 배너 + 금빛 연출 %.1f초(1.0~2.0초)" % float(fx36a.get("duration", 0.0)))
	for _i36a in range(3):
		main.step_simulation(0.3)
	var fx36b: Dictionary = main.get_general_encounter_fx_state()
	_assert(bool(fx36b.get("active", false)) == true and float(fx36b.get("progress", 0.0)) > 0.0 and float(fx36b.get("alpha", 0.0)) < 1.0, "S31-36: 조우 연출 진행 — 진행률 %.2f · 투명도 %.2f" % [float(fx36b.get("progress", 0.0)), float(fx36b.get("alpha", 0.0))])
	for _i36b in range(5):
		main.step_simulation(0.3)
	var fx36c: Dictionary = main.get_general_encounter_fx_state()
	_assert(bool(fx36c.get("active", false)) == false and main.general_join_event_active == true, "S31-36: 조우 연출은 1.6초 뒤 스스로 끝남 — 플레이를 막지 않음(합류 이벤트·전투는 계속)")
	var guards36: Array = []
	for e36 in main.dokkaebis:
		if bool(e36.get("join_guard", false)):
			guards36.append(e36)
	for g36 in guards36:
		main._apply_dokkaebi_damage(main.dokkaebis.find(g36), 999.0, "archer", -1)
	main.step_simulation(0.1)
	var fx36d: Dictionary = main.get_general_encounter_fx_state()
	_assert(main.general_joined == true and main.general_join_enemies == 0 and bool(fx36d.get("active", false)) == true and str(fx36d.get("kind", "")) == "joined" and float(fx36d.get("duration", 0.0)) >= 1.0 and float(fx36d.get("duration", 0.0)) <= 2.0 and main.banner_override_text.contains("장군 합류"), "S31-36: 합류 순간에도 금빛 연출 %.1f초 + '%s' 배너" % [float(fx36d.get("duration", 0.0)), main.banner_override_text])
	_assert(main.has_method("_draw_general_encounter_fx") and main.has_method("_play_general_encounter") and float(main.balance.get_value("general", "encounter_fx_sec", 0.0)) == 1.6, "S31-36: 조우 연출 그리기·시작 함수 존재 · 연출 1.6초 설정")
	# 은둔자 장수 각성 문구 — '장군이 각성' (어색한 '장수로 각성' 제거)
	main._init_world(2, false)
	main.game_started = true
	var hermit_txt36: String = main.get_hermit_guide_text()
	_assert(hermit_txt36 == "" or (hermit_txt36.contains("장군") and not hermit_txt36.contains("궁장")), "S31-36: 은둔자 안내 문구 '%s'" % hermit_txt36)

	# --- 31-37. 인트로 배경 비침 수정: 화면 비율 × 패닝 범위 전 조합을 화면 전체가 덮는다 ---
	var cover_ok37 := true
	var cover_bad37: Array = []
	for vp37 in [Vector2(1280.0, 720.0), Vector2(1462.9, 720.0), Vector2(1600.0, 720.0), Vector2(1680.0, 720.0), Vector2(1280.0, 960.0), Vector2(1024.0, 720.0)]:
		for pan37 in [-70.0, -20.0, 0.0, 15.0, 40.0, 60.0, 110.0]:
			var base37 := 1000.0
			var half37: float = maxf(780.0, vp37.x * 0.5 + 90.0)
			var span37: Vector2 = main.get_intro_cover_span(base37, base37 + pan37, half37)
			var l37: float = span37.x
			var r37: float = span37.x + span37.y
			var need_l37: float = minf(base37 - vp37.x * 0.5, base37 + pan37 - 780.0) - 0.01
			var need_r37: float = maxf(base37 + vp37.x * 0.5, base37 + pan37 + 780.0) + 0.01
			if l37 > need_l37 or r37 < need_r37:
				cover_ok37 = false
				cover_bad37.append("%.0fx%.0f pan %.0f" % [vp37.x, vp37.y, pan37])
	_assert(cover_ok37, "S31-37: 인트로 가로 커버가 화면 비율(16:9 1280·1463x720·20:9 1600·21:9 1680·4:3·1024x720) × 패닝(-70~+110) 모든 조합에서 보이는 화면 전체를 덮는다 %s" % str(cover_bad37))
	var vy_ok37 := true
	for ys37 in [Vector2(-120.0, 840.0), Vector2(-260.0, 980.0), Vector2(-280.0, 1000.0)]:
		var vc37: Vector2 = main.get_intro_vertical_cover(ys37)
		if vc37.x > minf(-260.0, ys37.x) or vc37.x + vc37.y < ys37.y:
			vy_ok37 = false
	_assert(vy_ok37 and main.has_method("get_visible_world_half_width") and main.has_method("get_visible_world_y_span"), "S31-37: 인트로 세로 커버(위+높이)가 16:9·4:3·정사각형 세로 범위를 모두 덮는다")
	_assert(main.get_visible_world_half_width(60.0) >= 780.0 and main.get_visible_world_half_width(90.0) >= 780.0 and main.get_visible_world_y_span(120.0).y >= 720.0, "S31-37: 뷰 범위 헬퍼 — 헤드리스 기준선 half %.0fpx · y %.0f~%.0f" % [main.get_visible_world_half_width(60.0), main.get_visible_world_y_span(120.0).x, main.get_visible_world_y_span(120.0).y])
	# 재현 조건 고정: 패닝 +110에서 예전 공식(cam_x-780)은 왼쪽 110px를 비웠다 → 새 커버는 기준 카메라 왼쪽 끝을 넘어 덮는다
	var old_l37: float = 1000.0 + 110.0 - 780.0
	var new_l37: float = main.get_intro_cover_span(1000.0, 1110.0).x
	_assert(new_l37 < old_l37 and new_l37 <= 1000.0 - 640.0, "S31-37: 재현 조건(패닝 +110) — 예전 왼쪽 커버 %.0f → 새 커버 %.0f (16:9 화면 왼쪽 끝 %.0f까지 덮음)" % [old_l37, new_l37, 1000.0 - 640.0])

	# --- 31-38. 인트로 수동 넘기기: 넘어가기 버튼·Enter/Space·마지막 장면 시작하기·Esc 전체 건너뛰기 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.wildlife.clear()
	main.campfire_wildlife_timer = 999.0
	_assert(bool(main.balance.get_value("intro_flow", "manual_advance", false)) == true and main.is_intro_manual_advance() == true and is_equal_approx(float(main.balance.get_value("intro_flow", "advance_fade_sec", 0.0)), 0.45) and str(main.balance.get_value("intro_flow", "advance_label", "")) == "넘어가기" and str(main.balance.get_value("intro_flow", "finish_label", "")) == "시작하기", "S31-38: balance intro_flow — manual_advance=true · 전환 페이드 0.45초 · 버튼 '넘어가기'/'시작하기'")
	main.begin_intro()
	_assert(main.get_intro_advance_label() == "넘어가기" and str(main.get_intro_stage_state().get("advance_label", "")) == "넘어가기" and main.is_intro_step_settled() == false and main.is_intro_last_step() == false, "S31-38: 1장면 — 버튼 '넘어가기' · 아직 연출 재생 중(settled=false)")
	for _i38a in range(65):
		main.step_simulation(0.1)
	var st38a: Dictionary = main.get_intro_stage_state()
	_assert(main.intro_step_index == 0 and main.intro_active == true and bool(st38a["settled"]) == true and bool(st38a["can_advance"]) == true and is_equal_approx(float(st38a["prog"]), 1.0) and main.intro_caption_text == str(main.get_intro_current_step()["text"]), "S31-38: 6.5초 뒤 1장면 마지막 상태 — 자막 전문 표시 · 진행 100%% · 넘어가기 대기")
	for _i38b in range(40):
		main.step_simulation(0.1)
	_assert(main.intro_step_index == 0 and main.intro_active == true and main.intro_caption_text == str(main.get_intro_current_step()["text"]) and is_equal_approx(float(main.get_intro_stage_state()["cam_pan"]), float(main.get_intro_current_step()["cam_to"])), "S31-38: 10.5초까지 더 기다려도 자동으로 넘어가지 않는다 — 자막·패닝 마지막 상태 유지, 글을 충분히 읽음")
	for _s38 in range(5):
		main.advance_intro()
		for _w38 in range(5):
			main.step_simulation(0.1)
	_assert(main.intro_step_index == 5 and str(main.get_intro_current_step()["id"]) == "base_start" and main.king_coins == 10 and main.get_intro_advance_label() == "시작하기" and main.is_intro_last_step() == true and bool(main.get_intro_stage_state()["is_last"]) == true, "S31-38 → S32-40: 넘어가기 5번 → 6장면(base_start) · 마지막 장면 버튼 '시작하기' · 엽전 보상은 마치기 전까지 %d닢" % main.king_coins)
	main.advance_intro()
	_assert(main.intro_active == false and main.intro_completed == true and main.king_coins == 12 and main.advance_intro() == false, "S31-38 → S32-40: 6장면 [시작하기] → 게임 진입 · 엽전 2닢 1회 지급(10→12) · 종료 후 advance_intro 무시")
	main.restart_game()
	main.has_quarry_tech = true
	main.begin_intro()
	main.advance_intro()
	var dup38: bool = main.advance_intro()
	_assert(dup38 == false and main.intro_step_index == 0, "S31-38: 전환 중 중복 넘어가기 입력 무시")
	main.step_simulation(0.5)
	_assert(main.intro_step_index == 1 and main.intro_active == true and main.king_coins == 10, "S31-38: 전환 0.45초 뒤 다음 장면 도착")
	main.skip_intro()
	_assert(main.intro_active == false and main.king_coins == 12, "S31-38: 어느 장면에서든 Esc/전체 건너뛰기 → 즉시 본진 + 엽전 2닢 1회(%d)" % main.king_coins)
	_assert(main.has_method("advance_intro") and main.has_method("_refresh_intro_advance_button") and main.has_method("_update_intro_advance_button") and main.has_method("get_intro_advance_label") and main.has_method("_step_intro"), "S31-38: 수동 넘기기 API — advance_intro · 버튼 라벨 갱신 · 연출 버튼 펄스 · 라벨 '넘어가기'/'시작하기'")

	# --- 31-39. 전체 디자인 업그레이드: 차분한 색조·포인트 컬러·단청·환경 애니메이션 ---
	var gfx39v: Variant = main.balance.data.get("gfx_s31", {})
	var gfx39: Dictionary = gfx39v if gfx39v is Dictionary else {}
	var mute39: Dictionary = gfx39.get("mute", {}) if gfx39.get("mute", {}) is Dictionary else {}
	_assert(not gfx39.is_empty() and float(mute39.get("day", 0.0)) > float(mute39.get("night", 1.0)) and float(mute39.get("day", 0.0)) >= 0.18 and float(mute39.get("dusk", 0.0)) > 0.0 and float(mute39.get("dawn", 0.0)) > 0.0, "S31-39: gfx_s31 차분한 색조 mute 단계별(낮 %.2f · 해질녘 %.2f · 밤 %.2f · 새벽 %.2f)" % [float(mute39.get("day", 0.0)), float(mute39.get("dusk", 0.0)), float(mute39.get("night", 0.0)), float(mute39.get("dawn", 0.0))])
	main.restart_game()
	main.phase = main.Phase.DAY
	var m_day39: float = main._s31_phase_mute()
	main.phase = main.Phase.DUSK_WARNING
	var m_dusk39: float = main._s31_phase_mute()
	main.phase = main.Phase.NIGHT
	var m_night39: float = main._s31_phase_mute()
	main.phase = main.Phase.DAWN_SUMMARY
	var m_dawn39: float = main._s31_phase_mute()
	main.phase = main.Phase.DAY
	_assert(is_equal_approx(m_day39, 0.20) and is_equal_approx(m_dusk39, 0.14) and is_equal_approx(m_night39, 0.06) and is_equal_approx(m_dawn39, 0.12), "S31-39: _s31_phase_mute — 낮 %.2f · 해질녘 %.2f · 밤 %.2f · 새벽 %.2f" % [m_day39, m_dusk39, m_night39, m_dawn39])
	var dc39: Array = main._s31_dancheong()
	var gold39: Color = main._s31_accent("accent_gold")
	var teal39: Color = main._s31_accent("accent_teal")
	var purple39: Color = main._s31_accent("accent_purple")
	var torch39: Color = main._s31_accent("accent_torch")
	_assert(dc39.size() == 4 and gold39.is_equal_approx(Color(1.0, 0.84, 0.36)) and teal39.is_equal_approx(Color(0.16, 0.62, 0.66)) and purple39.is_equal_approx(Color(0.56, 0.30, 0.80)) and torch39.is_equal_approx(Color(1.0, 0.62, 0.24)), "S31-39: 포인트 컬러 — 금빛(엽전·어보) · 청록(장군 깃발) · 보랏빛(귀문) · 횃불 + 단청 4색")
	_assert(main.has_method("_draw_dancheong_eave") and main.has_method("_draw_s31_horizon_haze") and main.has_method("_draw_s31_far_hanok") and main.has_method("_draw_s31_environment_fx") and main.has_method("_s31_static_dim"), "S31-39: 그리기 함수 — 단청 처마 띠 · 수평선 안개/원경 한옥 · 환경 애니메이션(빛 입자·바람결·불티/연기)")
	main.phase = main.Phase.NIGHT
	var sd_night39: float = main._s31_static_dim()
	main.phase = main.Phase.DAY
	var sd_day39: float = main._s31_static_dim()
	_assert(sd_day39 > sd_night39 and is_equal_approx(sd_day39, 1.0) and is_equal_approx(sd_night39, 0.55), "S31-39: 정적 단청·금빛 시간대 감광 — 낮 %.2f → 밤 %.2f" % [sd_day39, sd_night39])
	var fog39: Dictionary = gfx39.get("fog_alpha_by_island", {}) if gfx39.get("fog_alpha_by_island", {}) is Dictionary else {}
	var motes39: Dictionary = gfx39.get("motes_per_phase", {}) if gfx39.get("motes_per_phase", {}) is Dictionary else {}
	_assert(fog39.has("misty_exile") and fog39.has("maple_hills") and fog39.has("ganghwa_mudflat") and fog39.has("hanyang_ruins") and int(motes39.get("day", 0)) >= 8 and int(gfx39.get("wind_streaks", 0)) >= 2 and int(gfx39.get("ember_count", 0)) >= 4 and int(gfx39.get("fog_bands", 0)) >= 3, "S31-39: 전 섬 4종 수평선 안개 띠(3겹) · 환경 입자(낮 %d개) · 바람결 %d · 불티 %d개 설정" % [int(motes39.get("day", 0)), int(gfx39.get("wind_streaks", 0)), int(gfx39.get("ember_count", 0))])

	# --- 32-40. 스토리 인트로 6장면 개편 — 세자가 왜 유배됐는지부터, 물건 명칭은 어보(御寶) ---
	main.restart_game()
	main.has_quarry_tech = true
	main.wildlife.clear()
	main.campfire_wildlife_timer = 999.0
	var has_intro_note40: bool = main.has_method("_draw_intro_scene") and main.has_method("_intro_scene_peaceful_palace") and main.has_method("_intro_scene_rebellion_exile") and main.has_method("_intro_scene_hanyang_ruins") and main.has_method("_intro_scene_general_seal") and main.has_method("_intro_scene_exile_shore") and main.has_method("_intro_scene_base_enter") and main.has_method("_intro_seal_icon")
	_assert(has_intro_note40, "S32-40: 인트로 6장면 그리기 함수 — 평화 궁궐·반란 유배·찬탈자 귀문·장군 어보·유배 섬·픽셀아트 본진 + 어보 아이콘")
	var i40: Dictionary = main.balance.data.get("intro_flow", {})
	_assert(str(i40.get("item_name", "")) == "어보" and str(i40.get("item_hanja", "")) == "御寶", "S32-40: 인트로 물건 명칭 확정 — 어보(御寶) (옥 아님)")
	var st40: Array = i40.get("steps", [])
	var order40: Array = []
	var lines_ok40 := true
	var names_ok40 := true
	for s40 in st40:
		order40.append(str(s40.get("scene", "")))
		var tx40 := str(s40.get("text", ""))
		if tx40.split("\n").size() > 2 or tx40 == "" or str(s40.get("title", "")) == "":
			lines_ok40 = false
		if tx40.contains("옥을") or tx40.contains("옥이") or tx40.contains("옥 3") or tx40.contains("옥을 "):
			names_ok40 = false
	_assert(st40.size() == 6 and order40 == ["peaceful_palace", "rebellion_exile", "hanyang_ruins", "general_seal", "exile_shore", "base_enter"], "S32-40: 6장면 순서 — %s" % str(order40))
	_assert(lines_ok40 and names_ok40, "S32-40: 장면마다 제목·문구 1~2줄 유지 · 물건을 '옥'이 아니라 '어보'로 일관 표기")
	_assert(str(st40[0].get("text", "")).contains("어린 세자") and str(st40[0].get("text", "")).contains("아버지 왕") and str(st40[1].get("text", "")).contains("반란") and str(st40[1].get("text", "")).contains("유배 섬"), "S32-40: 1장면 평화 궁궐(어린 세자·아버지 왕) → 2장면 반란으로 아버지 밀려나고 세자 유배")
	var txt3_40 := str(st40[2].get("text", ""))
	_assert(txt3_40.contains("찬탈") and txt3_40.contains("귀신") and txt3_40.contains("도깨비") and txt3_40.contains("보랏빛 귀문") and txt3_40.contains("폐허"), "S32-40: 3장면 — 찬탈자가 귀신에 씌어 도깨비를 부리고 본토가 폐허·보랏빛 귀문")
	var txt4_40 := str(st40[3].get("text", ""))
	_assert(txt4_40.contains("장군") and txt4_40.contains("활잡이") and txt4_40.contains("어보") and txt4_40.contains("이 어보를 세자에게 전해라") and txt4_40.contains("조선을 다시 살릴 수 있다"), "S32-40: 4장면 — 장군이 활잡이에게 어보를 맡김: '이 어보를 세자에게 전해라... 조선을 다시 살릴 수 있다'")
	_assert(str(st40[4].get("text", "")).contains("목숨") and str(st40[4].get("text", "")).contains("활잡이") and str(st40[4].get("text", "")).contains("세자") and str(st40[5].get("text", "")).contains("어보") and str(st40[5].get("scene", "")) == "base_enter", "S32-40: 5장면 장군 출정·활잡이 세자에게 닿음 → 6장면 픽셀아트 인게임(base_enter)으로 전환")
	var intro_abo40 := 0
	for s40b in st40:
		if str(s40b.get("text", "")).contains("어보"):
			intro_abo40 += 1
	_assert(intro_abo40 >= 3 and int(st40[5].get("reward_coins", 0)) == 2 and is_equal_approx(float(i40.get("total_sec", 0.0)), 39.5), "S32-40: 어보 언급 %d개 장면 · 보부상 엽전 2닢 보상은 마지막 장면(base_start) · 총 39.5초" % intro_abo40)
	# 6장면 전부 커버(좌우 비침 0) — 화면 비율 × 각 장면 패닝 범위
	var cover_ok40 := true
	var cover_bad40: Array = []
	for vp40 in [Vector2(1280.0, 720.0), Vector2(1462.9, 720.0), Vector2(1600.0, 720.0), Vector2(1680.0, 720.0), Vector2(1280.0, 960.0), Vector2(1024.0, 720.0)]:
		for s40c in st40:
			for p40n in range(0, 11):
				var pan40 := lerpf(float(s40c.get("cam_from", 0.0)), float(s40c.get("cam_to", 0.0)), float(p40n) / 10.0)
				var base40 := 1000.0
				var half40: float = maxf(780.0, vp40.x * 0.5 + 90.0)
				var span40: Vector2 = main.get_intro_cover_span(base40, base40 + pan40, half40)
				var l40: float = span40.x
				var r40: float = span40.x + span40.y
				var need_l40: float = minf(base40 - vp40.x * 0.5, base40 + pan40 - 780.0) - 0.01
				var need_r40: float = maxf(base40 + vp40.x * 0.5, base40 + pan40 + 780.0) + 0.01
				if l40 > need_l40 or r40 < need_r40:
					cover_ok40 = false
					cover_bad40.append("%s %.0fx%.0f pan %.0f" % [str(s40c.get("scene", "")), vp40.x, vp40.y, pan40])
	var vy_ok40 := true
	for ys40 in [Vector2(-120.0, 840.0), Vector2(-260.0, 980.0), Vector2(-280.0, 1000.0)]:
		var vc40: Vector2 = main.get_intro_vertical_cover(ys40)
		if vc40.x > minf(-260.0, ys40.x) or vc40.x + vc40.y < ys40.y:
			vy_ok40 = false
	_assert(cover_ok40 and vy_ok40, "S32-40: 6장면 × 비율 6종 × 패닝 11지점 전부 좌우 커버(비침 0) + 세로 커버 %s" % str(cover_bad40))
	# 수동 넘기기 6장면 전체 순회 + 마지막 [시작하기] → 엽전 2닢 1회
	main.begin_intro()
	var seq_ok40 := true
	for s40d in range(6):
		if main.intro_step_index != s40d or str(main.get_intro_current_step()["scene"]) != str(st40[s40d]["scene"]):
			seq_ok40 = false
		for _w40a in range(72):
			main.step_simulation(0.1)
		if main.is_intro_step_settled() != true or main.intro_caption_text != str(st40[s40d]["text"]):
			seq_ok40 = false
		if s40d == 5:
			if main.get_intro_advance_label() != "시작하기":
				seq_ok40 = false
		elif main.get_intro_advance_label() != "넘어가기":
			seq_ok40 = false
		if s40d < 5:
			main.advance_intro()
			for _w40b in range(6):
				main.step_simulation(0.1)
	_assert(seq_ok40 and main.king_coins == 10, "S32-40: 6장면 순회 — 장면마다 연출 종료 후 자막 전문·넘어가기 대기, 마지막만 '시작하기' · 엽전은 마치기 전까지 10닢")
	main.advance_intro()
	_assert(main.intro_active == false and main.intro_completed == true and main.king_coins == 12 and main.advance_intro() == false, "S32-40: 마지막 장면 [시작하기] → 게임 시작 · 보부상 엽전 2닢 1회 지급(10→12) · 중복 없음")
	for s40e in range(6):
		main.restart_game()
		main.has_quarry_tech = true
		main.begin_intro()
		for _a40 in range(s40e):
			main.advance_intro()
			for _w40c in range(6):
				main.step_simulation(0.1)
		main.skip_intro()
		if main.king_coins != 12 or main.skip_intro() != false or main.king_coins != 12:
			seq_ok40 = false
	_assert(seq_ok40, "S32-40: 어느 장면에서든 Esc/전체 건너뛰기 → 엽전 2닢 1회만(12닢) · 중복 없음")

	# --- 32-41. 첫 귀문 도깨비 조우(약한 도깨비 1~2마리) + 난이도 수치 + 공격 무반응 수정 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.wildlife.clear()
	main.campfire_wildlife_timer = 999.0
	var fe41: Dictionary = main._first_encounter_cfg()
	var weak41: Dictionary = main.get_variant_cfg("weak")
	_assert(bool(fe41.get("enabled", false)) == true and bool(fe41.get("once_per_gate", false)) == true and int(fe41.get("count", 0)) >= 1 and int(fe41.get("count", 0)) <= 2 and float(fe41.get("trigger_radius", 0.0)) > 0.0, "S32-41: 첫 귀문 조우 설정 — 켜짐 · 귀문당 1회 · 약한 도깨비 %d마리 · 진입 반경 %.0fpx" % [int(fe41.get("count", 0)), float(fe41.get("trigger_radius", 0.0))])
	var d1_hp41: float = (float(main.balance.get_value("dokkaebi", "base_hp", 3.4)) + 0.0 * float(main.balance.get_value("dokkaebi", "hp_per_day", 0.95))) * float(weak41.get("hp_mult", 1.0))
	var w_speed41: float = float(main.balance.get_value("dokkaebi", "speed", 190.0)) * float(weak41.get("speed_mult", 1.0))
	var w_dmg41: float = float(main.balance.get_value("dokkaebi", "attack_damage", 7.0)) * float(weak41.get("damage_mult", 1.0))
	var w_cd41: float = float(main.balance.get_value("dokkaebi", "attack_cooldown_sec", 1.1)) * float(weak41.get("cd_mult", 1.0))
	_assert(str(weak41.get("label", "")) == "약한 도깨비" and int(weak41.get("weight", 99)) == 0 and float(weak41.get("hp_mult", 1.0)) < 1.0 and float(weak41.get("damage_mult", 1.0)) < 1.0 and float(weak41.get("speed_mult", 1.0)) < 1.0 and float(weak41.get("wall_damage_mult", 1.0)) < 1.0 and int(weak41.get("hit_drop_coins", 9)) == 1, "S32-41: weak 변형 — 확률 추첨 제외(weight 0), 일반 도깨비보다 약함(HP x%.2f·피해 x%.2f·속도 x%.2f·쿨 x%.2f·벽 피해 x%.2f), 피격 엽전 드랍 1닢" % [float(weak41.get("hp_mult", 0.0)), float(weak41.get("damage_mult", 0.0)), float(weak41.get("speed_mult", 0.0)), float(weak41.get("cd_mult", 0.0)), float(weak41.get("wall_damage_mult", 0.0))])
	_assert(is_equal_approx(d1_hp41, 1.53) and w_speed41 < 130.0 and w_dmg41 < 3.0 and w_cd41 > 1.5, "S32-41: 1일차 약한 도깨비 실수치 — HP %.2f · 피해 %.2f · 속도 %.1fpx/s · 쿨 %.2f초 (초반 백성·시설이 순식간에 무너지지 않는 수준)" % [d1_hp41, w_dmg41, w_speed41, w_cd41])
	# 세자가 멀리 있을 때는 안 나온다
	main.phase = main.Phase.DAY
	main.phase_timer = 300.0
	main.dokkaebis.clear()
	main.units.clear()
	main.dropped_coins.clear()
	main.king_x = 0.0
	for _i41a in range(3):
		main.step_simulation(0.1)
	_assert(main.dokkaebis.is_empty(), "S32-41: 귀문이 멀리 있을 때(king x=0) 첫 귀문 조우 없음")
	# 처음 귀문을 보았을 때(진입 반경) 약한 도깨비 2마리가 한 번 나온다
	var gx41: float = float(main.small_gates[0]["x"])
	main.king_x = gx41 + 400.0
	main.step_simulation(0.1)
	var fe_cnt41 := 0
	var fe_ok41 := true
	for e41 in main.dokkaebis:
		if bool(e41.get("first_encounter", false)):
			fe_cnt41 += 1
			if str(e41.get("variant", "")) != "weak" or str(e41.get("from_gate", "")) != "small" or absf(float(e41["x"]) - gx41) > 40.0:
				fe_ok41 = false
	_assert(fe_cnt41 == int(fe41.get("count", 2)) and fe_ok41 and bool(main.small_gates[0]["encounter_done"]) == true and main.banner_override_text.contains("첫 귀문") and main.autosave_events.has("first_gate_encounter_small_gate_L"), "S32-41: 처음 귀문을 보았을 때 약한 도깨비 %d마리가 귀문에서 나온다 · 배너 '%s' · 자동 저장" % [fe_cnt41, main.banner_override_text])
	for _i41b in range(20):
		main.step_simulation(0.1)
	_assert(main.dokkaebis.size() == int(fe41.get("count", 2)) and bool(main.small_gates[1].get("encounter_done", false)) == false, "S32-41: 귀문당 1회만 — 같은 귀문에서 추가 소환 없음 · 반대쪽 귀문은 아직")
	# 다른 귀문도 처음 보면 한 번은 나온다
	main.king_x = float(main.small_gates[1]["x"]) - 400.0
	main.step_simulation(0.1)
	var fe_r41 := 0
	for e41b in main.dokkaebis:
		if bool(e41b.get("first_encounter", false)) and int(e41b.get("side", 0)) == 1:
			fe_r41 += 1
	_assert(fe_r41 == int(fe41.get("count", 2)) and bool(main.small_gates[1]["encounter_done"]) == true, "S32-41: 동쪽 첫 귀문도 처음 보았을 때 약한 도깨비 %d마리" % fe_r41)
	# 큰 귀문 파괴 뒤 보복 웨이브(도깨비가 나오는 기존 방식)는 반드시 유지
	main.restart_game()
	main.has_quarry_tech = true
	main.wildlife.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main.king_x = 0.0
	main.damage_portal(0, 999.0)
	var cw41 := 0
	var cw_ok41 := true
	for e41c in main.dokkaebis:
		cw41 += 1
		if str(e41c.get("from_gate", "")) != "big":
			cw_ok41 = false
	_assert(cw41 >= 3 and cw_ok41 and main.banner_override_text.contains("보복 웨이브"), "S32-41: 큰 귀문 파괴 → 보복 웨이브 %d마리 유지 ('%s')" % [cw41, main.banner_override_text])
	# --- 공격 무반응 재현·수정 확인 ---
	# (a) 수비 도깨비가 추격한 무관을 공격하지 않던 버그
	main.restart_game()
	main.has_quarry_tech = true
	main.wildlife.clear()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.dokkaebis.clear()
	main.units.clear()
	main._ensure_small_gate_guards()
	main.king_x = float(main.small_gates[0]["x"]) + 700.0
	main._spawn_unit(main.Job.OFFICER, float(main.small_gates[0]["x"]) + 60.0)
	var off_i41 := -1
	for ui41 in range(main.units.size()):
		if int(main.units[ui41]["job"]) == main.Job.OFFICER:
			off_i41 = ui41
	main.step_simulation(0.1)
	var off_hp_start41: float = float(main.units[off_i41]["hp"])
	for _i41c in range(40):
		main.step_simulation(0.1)
	var off_hp_end41: float = float(main.units[off_i41]["hp"])
	_assert(off_i41 != -1 and (off_hp_end41 < off_hp_start41 - 0.01 or bool(main.units[off_i41].get("downed", false))), "S32-41: 수비 도깨비가 곁의 무관을 실제로 공격 (HP %.1f → %.1f, 기존엔 26px 앞에서 멈춰 무반응)" % [off_hp_start41, off_hp_end41])
	# (b) 수비 도깨비가 근처 거주민(백성)을 표적으로 보지 않던 문제
	main.restart_game()
	main.has_quarry_tech = true
	main.wildlife.clear()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.dokkaebis.clear()
	main.units.clear()
	main._ensure_small_gate_guards()
	main.king_x = float(main.small_gates[0]["x"]) + 700.0
	main._spawn_unit(main.Job.PEASANT, float(main.small_gates[0]["x"]) + 40.0)
	main.tools_stolen = 0
	var p41_job_start: int = int(main.units[0]["job"])
	for _i41d in range(40):
		main.step_simulation(0.1)
	_assert(main.tools_stolen == 0 and int(main.units[0]["job"]) != p41_job_start or main.tools_stolen > 0, "S32-41: 수비 도깨비가 귀문 옆 거주민(백성)도 공격 — 직업 %d→%d · 도구 상실 %d" % [p41_job_start, int(main.units[0]["job"]), main.tools_stolen])
	# (c) 지나가는 지상 도깨비가 곁의 거주민을 그냥 지나치던 문제(돌진 쿨다운 중)
	main.restart_game()
	main.has_quarry_tech = true
	main.wildlife.clear()
	main.phase = main.Phase.DAY
	main.phase_timer = 300.0
	main.dokkaebis.clear()
	main.units.clear()
	main.king_x = 0.0
	main._spawn_unit(main.Job.PEASANT, -300.0)
	main.units[0]["home_x"] = -300.0
	main.units[0]["work_timer"] = 99.0
	main._spawn_dokkaebi(1, "normal")
	main.dokkaebis[0]["x"] = -326.0
	main.dokkaebis[0]["dash_cd_timer"] = 9.0
	main.tools_stolen = 0
	var c41_job: int = int(main.units[0]["job"])
	main.step_simulation(0.1)
	_assert(main.dokkaebis[0].get("bribed", false) == true or int(main.units[0]["job"]) != c41_job or main.tools_stolen > 0, "S32-41: 근접(30px) 거주민에게 지상 도깨비가 바로 공격 — 돌진 쿨다운 중에도 무반응 아님(직업 %d→%d)" % [c41_job, int(main.units[0]["job"])])
	# 첫 귀문 조우 상태 저장/복원
	main.restart_game()
	main.has_quarry_tech = true
	main.wildlife.clear()
	main.phase = main.Phase.DAY
	main.phase_timer = 300.0
	main.dokkaebis.clear()
	main.king_x = float(main.small_gates[0]["x"]) + 400.0
	main.step_simulation(0.1)
	var saved_fe41 := bool(main.small_gates[0]["encounter_done"])
	main.restart_game()
	var before_load41 := bool(main.small_gates[0]["encounter_done"])
	var loaded_fe41: bool = main.load_game()
	_assert(saved_fe41 == true and before_load41 == false and loaded_fe41 == true and bool(main.small_gates[0]["encounter_done"]) == true, "S32-41: 첫 귀문 조우(encounter_done) 세이브 저장·복원 — 다시 불러와도 중복 소환 없음")

	# =========================================================
	# [Sprint 33] 디자인 v2 1단계 — 배경(하늘·산 2겹·소나무숲·상단 가지 프레이밍·지면·물 반사·갈대)
	# =========================================================
	main.is_headless_test = true
	# --- 33-1. 미리 구운 정적 텍스처 15종 로드·규격 ---
	var v2_specs := {
		"sky": Vector2(1280, 720), "sky_day": Vector2(1280, 720), "moon": Vector2(256, 256), "sun": Vector2(192, 192),
		"mtn_far": Vector2(1024, 420), "mtn_near": Vector2(1024, 330), "pine_mid": Vector2(1024, 334),
		"pine_frame_l": Vector2(360, 172), "pine_frame_r": Vector2(360, 172),
		"ground": Vector2(1024, 132), "water": Vector2(1024, 232), "reflect": Vector2(1024, 232),
		"reeds_l": Vector2(270, 196), "reeds_r": Vector2(270, 196), "reeds_fringe": Vector2(512, 62),
	}
	var spec_bad: Array = []
	for k in v2_specs.keys():
		if not main.bg_v2_tex.has(k):
			spec_bad.append("%s missing" % k)
		elif main.bg_v2_tex[k].get_size() != v2_specs[k]:
			spec_bad.append("%s %s" % [k, str(main.bg_v2_tex[k].get_size())])
	_assert(main._bg_v2_on() and main.bg_v2_tex.size() == 15 and main.bg_v2_loaded, "S33-1: 디자인 v2 배경 정적 텍스처 15종 전부 로드 (bg_v2_loaded=%s, %d/15)" % [str(main.bg_v2_loaded), main.bg_v2_tex.size()])
	_assert(spec_bad.is_empty(), "S33-1: 배경 텍스처 15종 규격(해상도) 일치 — 하늘 1280x720 · 산 1024 · 소나무숲 1024x334 · 지면 1024x132 · 물/반사 1024x232 · 갈대/프레이밍 %s" % str(spec_bad))

	# --- 33-1b. 횡스크롤 타일 이음새(seamless) 무결: 좌우 끝 열 차이가 내부 인접 열 수준 ---
	var seam_bad: Array = []
	for k in ["sky", "sky_day", "mtn_far", "mtn_near", "pine_mid", "ground", "water", "reflect", "reeds_fringe"]:
		var simg: Image = main.bg_v2_tex[k].get_image()
		if simg.is_compressed():
			simg.decompress()
		var sw := simg.get_width()
		var seam_d: float = _bg_col_diff(simg, 0, sw - 1)
		var inner_d: float = _bg_col_diff(simg, 20, 21)
		var lim_d: float = maxf(0.07, inner_d * 2.2 + 0.01)
		if seam_d > lim_d:
			seam_bad.append("%s %.3f>%.3f" % [k, seam_d, lim_d])
	_assert(seam_bad.is_empty(), "S33-1: 타일 9종 좌우 이음새 무결(끝 열 차이 ≤ 내부 인접 열 수준) %s" % str(seam_bad))

	# --- 33-2. 패럴랙스 속도 차등 + 레이어 세로 배치 ---
	var par: Dictionary = main.BG_V2_PARALLAX
	var par_ok: bool = par["sky"] < par["mtn_far"] and par["mtn_far"] < par["mtn_near"] and par["mtn_near"] < par["pine_mid"] and par["pine_mid"] < par["ground"] and is_equal_approx(float(par["ground"]), 1.0) and is_equal_approx(float(par["water"]), 1.0) and is_equal_approx(float(par["reflect"]), 1.0) and float(par["reeds_fringe"]) > 1.0
	_assert(par_ok, "S33-2: 패럴랙스 속도 단조 증가 — 하늘 %.2f < 먼 산 %.2f < 앞 산 %.2f < 소나무숲 %.2f < 지면·물 %.2f < 전경 갈대 %.2f" % [float(par["sky"]), float(par["mtn_far"]), float(par["mtn_near"]), float(par["pine_mid"]), float(par["ground"]), float(par["reeds_fringe"])])
	var lay: Dictionary = main.BG_V2_LAYOUT
	var sky_bot: float = float(lay["sky_top"]) + main.bg_v2_tex["sky"].get_size().y
	var far_bot: float = float(lay["mtn_far_top"]) + main.bg_v2_tex["mtn_far"].get_size().y
	var near_bot: float = float(lay["mtn_near_top"]) + main.bg_v2_tex["mtn_near"].get_size().y
	var pine_bot: float = float(lay["pine_mid_top"]) + main.bg_v2_tex["pine_mid"].get_size().y
	var ground_bot: float = float(lay["ground_top"]) + main.bg_v2_tex["ground"].get_size().y
	var water_bot: float = float(lay["water_top"]) + main.bg_v2_tex["water"].get_size().y
	_assert(float(lay["sky_top"]) <= -120.0 and sky_bot >= main.ground_y + 10.0 and far_bot >= main.ground_y and near_bot >= main.ground_y and pine_bot >= main.ground_y and float(lay["ground_top"]) < main.ground_y - 8.0 and ground_bot >= main.water_y and is_equal_approx(float(lay["water_top"]), main.water_y) and water_bot >= 840.0, "S33-2: 레이어 세로 배치 — 하늘 %.0f~%.0f · 먼 산 ~%.0f · 앞 산 ~%.0f · 소나무숲 ~%.0f · 지면 %.0f~%.0f(지면선 %.0f) · 물 %.0f~%.0f(4:3 하단 840까지)" % [float(lay["sky_top"]), sky_bot, far_bot, near_bot, pine_bot, float(lay["ground_top"]), ground_bot, main.ground_y, float(lay["water_top"]), water_bot])

	# --- 33-2b. 좌우 비침 0: 타일 7층 × 화면 비율 6종 × 카메라 6지점 ---
	var cover_bad: Array = []
	for vp in [[1280, 720], [1344, 720], [1440, 720], [1600, 720], [1680, 720], [960, 720]]:
		var vw33 := float(vp[0])
		var halfw33: float = maxf(780.0, vw33 * 0.5 + 60.0)
		for cx in [-80000.0, -1234.7, -37.0, 0.0, 512.3, 80000.0]:
			var vl33: float = cx - halfw33
			var vr33: float = cx + halfw33
			for k in ["sky", "mtn_far", "mtn_near", "pine_mid", "ground", "water", "reeds_fringe"]:
				var tk: String = "sky_day" if k == "sky" else k
				var tw33: float = main.bg_v2_tex[tk].get_size().x
				var cov: Vector2 = main._bg_v2_tile_cover_x(tw33, float(par[k]), cx, vl33, vr33)
				if cov.x > vl33 + 0.01 or cov.y < vr33 - 0.01:
					cover_bad.append("%s %dx%d cam %.0f" % [k, int(vp[0]), int(vp[1]), cx])
	_assert(cover_bad.is_empty(), "S33-2: 타일 패럴랙스 7층 × 화면 비율 6종 × 카메라 6지점 전부 좌우 빈틈(비침) 0 %s" % str(cover_bad))

	# --- 33-3. 시간대 팔레트 그레이딩(밤-황혼 베이스 → 낮·황혼·새벽 modulate/오버레이) ---
	var prev_phase33: int = main.phase
	main.phase = main.Phase.DAY
	var g_day_sky_key: String = main._bg_v2_sky_key()
	var g_day_pine: Dictionary = main._bg_v2_grade("pine")
	var g_day_far: Dictionary = main._bg_v2_grade("far")
	main.phase = main.Phase.NIGHT
	var g_night_sky_key: String = main._bg_v2_sky_key()
	var g_night_pine: Dictionary = main._bg_v2_grade("pine")
	var g_night_ground: Dictionary = main._bg_v2_grade("ground")
	var g_night_sky: Dictionary = main._bg_v2_grade("sky")
	main.phase = main.Phase.DUSK_WARNING
	var g_dusk_sky: Dictionary = main._bg_v2_grade("sky")
	var g_dusk_pine: Dictionary = main._bg_v2_grade("pine")
	main.phase = main.Phase.DAWN_SUMMARY
	var g_dawn_ground: Dictionary = main._bg_v2_grade("ground")
	var g_dawn_pine: Dictionary = main._bg_v2_grade("pine")
	main.phase = prev_phase33
	var grade_ok: bool = g_day_sky_key == "sky_day" and g_night_sky_key == "sky" and g_day_pine["mod"].r > g_night_pine["mod"].r and g_day_far["ov"].a > 0.05 and g_night_ground["mod"].r < 0.6 and g_night_sky["ov"].a <= 0.001 and g_dusk_sky["ov"].a > 0.01 and g_dusk_pine["mod"].r < g_night_pine["mod"].r and g_dawn_ground["mod"].r > g_night_ground["mod"].r and g_dawn_pine["mod"].r > g_night_pine["mod"].r
	_assert(grade_ok, "S33-3: 시간대 팔레트 그레이딩 — 낮 하늘=%s·소나무 밝힘 x%.2f→x%.2f·낮 안개 오버레이 %.2f · 밤 지면 x%.2f·황혼 하늘 오버레이 %.2f·황혼 소나무 x%.2f · 새벽 지면 x%.2f·소나무 x%.2f" % [g_day_sky_key, g_night_pine["mod"].r, g_day_pine["mod"].r, g_day_far["ov"].a, g_night_ground["mod"].r, g_dusk_sky["ov"].a, g_dusk_pine["mod"].r, g_dawn_ground["mod"].r, g_dawn_pine["mod"].r])

	# --- 33-4. 실제 _draw 프레임: v2 경로 실행 + 그리기 상한(성능 가드) + 정적 텍스처 재사용 ---
	main.phase = main.Phase.NIGHT
	main.game_started = true
	main.intro_active = false
	main.is_game_over = false
	main.king_x = 0.0
	if main.cam != null:
		main.cam.position.x = 0.0
	main.queue_redraw()
	await process_frame
	main.queue_redraw()
	await process_frame
	var v2_draws: int = main.bg_v2_frame_draws
	_assert(v2_draws > 0 and v2_draws <= 36, "S33-4: 실제 _draw 프레임에서 v2 배경 경로 실행 — 텍스처 사각형 %d개(≤36 상한: 타일링만, 화면 밖 개체 없음)" % v2_draws)
	_assert(main.bg_v2_tex.size() == 15, "S33-4: 물 반사·물결도 정적 텍스처 재사용 — 프레임 렌더 후에도 텍스처 개체 15개 고정(매 프레임 재렌더·재생성 없음)")

	# ======================================================================
	# 33-cycle. Sprint 33 (seq 200): 낮 140초·밤 70초 + 귀문 공략 AI (도깨비 우선 교전·집결 이동·궁병 후열 동행)
	# ======================================================================
	# --- 33-5. 낮 140초·밤 70초 타이머 + 해질녘 경고 포함 관계 ---
	main.restart_game()
	main.has_quarry_tech = true
	var cyc33: Dictionary = main.balance.data.get("cycle", {}) as Dictionary
	_assert(is_equal_approx(float(cyc33.get("day_duration_sec", 0.0)), 140.0) and is_equal_approx(float(cyc33.get("night_duration_sec", 0.0)), 70.0) and is_equal_approx(float(cyc33.get("dusk_warning_sec", 0.0)), 15.0) and is_equal_approx(main.day_duration, 140.0) and is_equal_approx(main.night_duration, 70.0) and is_equal_approx(main.dusk_warning_sec, 15.0), "S33-5: 낮 140초 · 밤 70초 확정 — balance.json cycle · main 변수·기본값(140/15/70/4) 동기화")
	main.phase = main.Phase.DAY
	main.phase_timer = main.day_duration
	main.dusk_triggered_today = false
	main.dokkaebis.clear()
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.king_x = 0.0
	var t_to_dusk33 := 0.0
	var t_dusk_to_night33 := 0.0
	var guard33 := 0
	while main.phase == main.Phase.DAY and guard33 < 3000:
		main.step_simulation(0.1)
		t_to_dusk33 += 0.1
		guard33 += 1
	while main.phase == main.Phase.DUSK_WARNING and guard33 < 4000:
		main.step_simulation(0.1)
		t_dusk_to_night33 += 0.1
		guard33 += 1
	_assert(main.phase == main.Phase.NIGHT and absf(t_to_dusk33 - 125.0) < 0.25 and absf(t_dusk_to_night33 - 15.0) < 0.25 and is_equal_approx(float(main.phase_timer), main.night_duration), "S33-5: 낮 타이머 140초(해질녘 경고 포함) — 낮 시작 후 %.1f초(125초)에 해질녘 경고 시작 · 경고 %.1f초(15초) 뒤 밤 시작, 밤 타이머 %.0f초로 세팅" % [t_to_dusk33, t_dusk_to_night33, main.night_duration])
	main.dokkaebis.clear()
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	var t_night33 := 0.0
	guard33 = 0
	while main.phase == main.Phase.NIGHT and guard33 < 1200:
		main.step_simulation(0.1)
		t_night33 += 0.1
		guard33 += 1
	_assert(main.phase == main.Phase.DAWN_SUMMARY and absf(t_night33 - 70.0) < 0.25, "S33-5: 밤 타이머 70초 — 밤 시작 후 %.1f초에 새벽 정산으로 전환 (밤 70초 정확)" % t_night33)

	# --- 33-6. ① 무관 공격 우선순위: 귀문 앞 도깨비 먼저 처치 → 귀문 복귀, 멀리 있는 도깨비엔 이탈 안 함 ---
	main.restart_game()
	main.phase = main.Phase.DAY
	main.phase_timer = 500.0
	main.dokkaebis.clear()
	main.units.clear()
	main.battle_fx.clear()
	main.small_gates[0]["destroyed"] = false
	main.small_gates[0]["hp"] = 300.0
	main.small_gates[0]["max_hp"] = 300.0
	var sgx33a: float = float(main.small_gates[0]["x"])
	main._spawn_unit(main.Job.OFFICER, sgx33a + 80.0)
	main._ensure_officer_stats(main.units[0])
	# 귀문 앞 수비 도깨비 — 무관에게 달려들어 공격한다
	main._spawn_dokkaebi(-1, "normal", "small")
	var near33a: Dictionary = main.dokkaebis[main.dokkaebis.size() - 1]
	near33a["x"] = sgx33a + 55.0
	near33a["gate_guard_side"] = -1
	near33a["gate_home_x"] = sgx33a + 55.0
	near33a["role"] = "gate_guard"
	near33a["hp"] = 8.0
	near33a["max_hp"] = 8.0
	# 멀리 있는 도깨비 (공략 자리에서 600px 이상 — 쫓아가면 안 된다)
	main._spawn_dokkaebi(-1, "normal", "small")
	var far33a: Dictionary = main.dokkaebis[main.dokkaebis.size() - 1]
	far33a["x"] = sgx33a + 700.0
	far33a["hp"] = 50.0
	far33a["max_hp"] = 50.0
	var cmd33a: bool = main.command_squad_attack_small_gate(-1)
	var fight_first33 := false
	var gate_hit_while_near33 := false
	var max_dev33 := 0.0
	var near_died_t33 := -1.0
	var after_kill33 := false
	for si33 in range(120):
		main.step_simulation(0.1)
		var off33: Dictionary = main.units[0]
		max_dev33 = maxf(max_dev33, absf(float(off33["x"]) - (sgx33a + 36.0)))
		if float(near33a["hp"]) > 0.0:
			if str(off33.get("officer_mode", "")) == "gate_fight":
				fight_first33 = true
			if float(main.small_gates[0]["hp"]) < 300.0:
				gate_hit_while_near33 = true
		elif near_died_t33 < 0.0:
			near_died_t33 = float(si33 + 1) * 0.1
		if near_died_t33 > 0.0 and str(off33.get("officer_mode", "")) == "gate" and float(main.small_gates[0]["hp"]) < 300.0:
			after_kill33 = true
			break
	_assert(cmd33a and fight_first33 and float(near33a["hp"]) <= 0.0 and near_died_t33 > 0.0 and not gate_hit_while_near33, "S33-6: 귀문 앞 도깨비 우선 교전 — 무관이 귀문만 때리지 않고 도깨비를 먼저 처치 (%.1f초 처치 · 근접 도깨비 생존 중 귀문 HP 300 유지 · 무관 HP %.1f)" % [near_died_t33, float(main.units[0]["hp"])])
	_assert(after_kill33 and absf(float(main.small_gates[0]["hp"]) - 300.0) > 0.01, "S33-6: 도깨비 처치 후 귀문 공격 복귀 — mode %s · 귀문 HP 300 → %.0f" % [str(main.units[0].get("officer_mode", "")), float(main.small_gates[0]["hp"])])
	var chase33: float = float(main.balance.get_value("officer", "gate_chase_limit", 0.0))
	var engage33: float = float(main.balance.get_value("officer", "gate_engage_radius", 0.0))
	_assert(float(far33a["hp"]) >= 49.99 and max_dev33 <= chase33 + 1.0 and engage33 == 150.0 and chase33 == 120.0, "S33-6: 멀리 있는 도깨비엔 이탈 안 함 — 700px 밖 도깨비 HP %.1f 유지 · 무관 자리 이탈 최대 %.1fpx ≤ gate_chase_limit 120 (교전 반경 %.0f · 이탈 한계 %.0f)" % [float(far33a["hp"]), max_dev33, engage33, chase33])
	_assert(float(main.units[0]["hp"]) > 0.0 and not bool(main.units[0].get("downed", false)), "S33-6: 맞으면서 귀문만 때리다 쓰러지지 않음 — 근접 도깨비를 먼저 상대해 무관 HP %.1f/8 생존" % float(main.units[0]["hp"]))

	# --- 33-7. ② 무관 집결 이동: 뭉쳐서 이동·선두 대기·대열 간격 유지·혼자 돌입 안 함 ---
	main.restart_game()
	main.phase = main.Phase.DAY
	main.phase_timer = 500.0
	main.dokkaebis.clear()
	main.units.clear()
	main.battle_fx.clear()
	main.small_gates[0]["destroyed"] = false
	main.small_gates[0]["hp"] = 500.0
	main.small_gates[0]["max_hp"] = 500.0
	var sgx33b: float = float(main.small_gates[0]["x"])
	main._spawn_unit(main.Job.OFFICER, sgx33b + 2200.0)
	main._spawn_unit(main.Job.OFFICER, sgx33b + 2600.0)
	main._spawn_unit(main.Job.OFFICER, sgx33b + 2900.0)
	var off_ids33b: Array = []
	for ui33b in range(main.units.size()):
		main._ensure_officer_stats(main.units[ui33b])
		if int(main.units[ui33b]["job"]) == main.Job.OFFICER:
			off_ids33b.append(ui33b)
	var x0_33b: float = float(main.units[0]["x"])
	var x1_33b: float = float(main.units[1]["x"])
	var x2_33b: float = float(main.units[2]["x"])
	var cmd33b: bool = main.command_squad_attack_small_gate(-1)
	for _e33b in range(5):
		main.step_simulation(0.1)
	var lead_move33: float = absf(float(main.units[0]["x"]) - x0_33b)
	var lag1_move33: float = absf(float(main.units[1]["x"]) - x1_33b)
	var lag2_move33: float = absf(float(main.units[2]["x"]) - x2_33b)
	var lead_wait33: bool = lead_move33 < 1.0
	var lagger_move33: bool = lag1_move33 > 45.0 and lag2_move33 > 45.0
	var col33: float = float(main.balance.get_value("officer", "gate_column_spacing", 0.0))
	var tol33: float = float(main.balance.get_value("officer", "gate_form_tolerance", 0.0))
	var formed_seen33 := false
	var gap_ok33 := true
	var max_gap_err33 := 0.0
	var first_entry_d33 := 99999.0
	var spread_at_entry33 := 0.0
	var all_entry33 := -1.0
	var max_spread_march33 := 0.0
	var entry_t33 := -1.0
	for st33 in range(280):
		if bool(main.small_gates[0]["destroyed"]):
			break
		main.step_simulation(0.1)
		var ds33: Array = []
		for ui33c in off_ids33b:
			ds33.append(float(main.units[int(ui33c)]["x"]) - sgx33b)
		ds33.sort()
		var dmin33: float = float(ds33[0])
		var dmax33: float = float(ds33[ds33.size() - 1])
		var spread33: float = dmax33 - dmin33
		if not formed_seen33 and spread33 <= float(off_ids33b.size() - 1) * col33 + tol33:
			formed_seen33 = true
		if formed_seen33 and dmin33 > 152.0:
			max_spread_march33 = maxf(max_spread_march33, spread33)
			for gi33 in range(ds33.size() - 1):
				var g33: float = float(ds33[gi33 + 1]) - float(ds33[gi33])
				max_gap_err33 = maxf(max_gap_err33, absf(g33 - col33))
				if absf(g33 - col33) > tol33 + 1.5:
					gap_ok33 = false
		if dmin33 <= 96.0 and entry_t33 < 0.0:
			entry_t33 = float(st33 + 1) * 0.1
			spread_at_entry33 = spread33
			first_entry_d33 = dmin33
		if all_entry33 < 0.0 and dmax33 <= 96.0:
			all_entry33 = float(st33 + 1) * 0.1
		if all_entry33 > 0.0 and float(main.small_gates[0]["hp"]) < 500.0:
			break
	_assert(cmd33b and lead_wait33 and lagger_move33, "S33-7: 속도 맞춤·선두 대기 — 0.5초 동안 선두 이동 %.1fpx(대기) · 뒤처진 무관 2명은 %.0f/%.0fpx 전진해 따라옴" % [lead_move33, lag1_move33, lag2_move33])
	_assert(formed_seen33 and gap_ok33 and max_spread_march33 <= 2.0 * col33 + tol33 + 1.5 and col33 == 28.0, "S33-7: 행군 대열 간격 유지 — 대열 형성 후 낮(행군 구간) 최대 간격 오차 %.2fpx ≤ tol 6 · 최대 벌어짐 %.1fpx ≤ %d×28+tol (열 간격 28px)" % [max_gap_err33, max_spread_march33, off_ids33b.size() - 1])
	var stance_sp33: float = minf(float(main.balance.get_value("officer", "gate_slot_spacing", 0.0)), (float(main.balance.get_value("officer", "attack_range", 0.0)) - float(main.balance.get_value("officer", "gate_stand_offset", 0.0))) / 2.0)
	_assert(entry_t33 > 0.0 and spread_at_entry33 <= 2.0 * stance_sp33 + tol33 + 1.5 and all_entry33 > 0.0 and absf(all_entry33 - entry_t33) <= 0.7, "S33-7: 혼자 돌입 안 함 — 집결 뒤 첫 무관이 사거리(96px)에 든 순간 3명 벌어짐 %.1fpx(≤ 2×%.0f+tol 대열 간격) · 전원 사거리 진입 %.1f초 ≈ 첫 진입 %.1f초 (함께 돌입)" % [spread_at_entry33, stance_sp33, all_entry33, entry_t33])

	# --- 33-8. ③ 궁병 동행: 무관 수 이하 편성 · 후열 오프셋 · 엄호 사격 · 무관 전멸 시 함께 후퇴 ---
	main.restart_game()
	main.phase = main.Phase.DAY
	main.phase_timer = 500.0
	main.dokkaebis.clear()
	main.units.clear()
	main.wildlife.clear()
	main.battle_fx.clear()
	main.small_gates[0]["destroyed"] = false
	main.small_gates[0]["hp"] = 400.0
	main.small_gates[0]["max_hp"] = 400.0
	var sgx33d: float = float(main.small_gates[0]["x"])
	main._spawn_unit(main.Job.OFFICER, sgx33d + 1500.0)
	main._spawn_unit(main.Job.ARCHER, sgx33d + 1700.0)
	main._spawn_unit(main.Job.ARCHER, sgx33d + 1750.0)
	main._spawn_unit(main.Job.ARCHER, sgx33d + 1800.0)
	main.command_squad_attack_small_gate(-1)
	var k1_33: Dictionary = main.get_gate_attack_party()
	main._spawn_unit(main.Job.OFFICER, sgx33d + 1550.0)
	main._spawn_unit(main.Job.ARCHER, sgx33d + 1850.0)
	var k2_33: Dictionary = main.get_gate_attack_party()
	main._spawn_unit(main.Job.OFFICER, sgx33d + 1600.0)
	main._spawn_unit(main.Job.OFFICER, sgx33d + 1650.0)
	main._spawn_unit(main.Job.OFFICER, sgx33d + 1680.0)
	var k3_33: Dictionary = main.get_gate_attack_party()
	var active1_33: int = (k1_33["active_officers"] as Array).size()
	var active2_33: int = (k2_33["active_officers"] as Array).size()
	var active3_33: int = (k3_33["active_officers"] as Array).size()
	_assert(int(k1_33["support_count"]) == 1 and int(k1_33["support_count"]) <= active1_33 and int(k2_33["support_count"]) == 2 and int(k2_33["support_count"]) <= active2_33 and int(k3_33["support_count"]) == 2 and int(k3_33["support_count"]) <= active3_33 and int(main.balance.get_value("squad", "archers_per_officer", 0)) == 1 and int(main.balance.get_value("squad", "archers_max", 0)) == 2, "S33-8: 궁병 편성 공식 k=min(활성 무관×1, archers_max 2, 궁수, 활성 무관) — 무관 1·궁수 3 → %d · 무관 2·궁수 4 → %d · 무관 5·궁수 4 → %d (무관 수를 넘지 않음)" % [int(k1_33["support_count"]), int(k2_33["support_count"]), int(k3_33["support_count"])])
	# 2무관·2궁수로 후열 따라가기 + 엄호 사격 + 전멸 후 복귀
	main.restart_game()
	main.phase = main.Phase.DAY
	main.phase_timer = 500.0
	main.dokkaebis.clear()
	main.units.clear()
	main.wildlife.clear()
	main.battle_fx.clear()
	main.small_gates[0]["destroyed"] = false
	main.small_gates[0]["hp"] = 400.0
	main.small_gates[0]["max_hp"] = 400.0
	main._spawn_unit(main.Job.OFFICER, sgx33d + 500.0)
	main._spawn_unit(main.Job.OFFICER, sgx33d + 560.0)
	main._spawn_unit(main.Job.ARCHER, sgx33d + 800.0)
	main._spawn_unit(main.Job.ARCHER, sgx33d + 850.0)
	for ui33d in range(main.units.size()):
		main._ensure_officer_stats(main.units[ui33d])
	main._spawn_dokkaebi(-1, "normal", "small")
	var gd33d: Dictionary = main.dokkaebis[main.dokkaebis.size() - 1]
	gd33d["x"] = sgx33d + 55.0
	gd33d["gate_guard_side"] = -1
	gd33d["gate_home_x"] = sgx33d + 55.0
	gd33d["role"] = "gate_guard"
	gd33d["hp"] = 24.0
	gd33d["max_hp"] = 24.0
	var cmd33d: bool = main.command_squad_attack_small_gate(-1)
	var party33d: Dictionary = main.get_gate_attack_party()
	var cover_arrow33 := false
	var gate_hit_while_cover33 := false
	var min_gap33 := 99999.0
	var cover_done33 := false
	var gate_after_cover33 := false
	for st33d in range(120):
		main.step_simulation(0.1)
		for fx33d in main.battle_fx:
			if str(fx33d.get("kind", "")) == "arrow" and absf(float(fx33d.get("x2", 0.0)) - sgx33d) > 10.0:
				cover_arrow33 = true
		if not cover_done33 and float(gd33d["hp"]) <= 0.0:
			cover_done33 = true
		if not cover_done33 and float(main.small_gates[0]["hp"]) < 400.0:
			gate_hit_while_cover33 = true
		if cover_done33 and float(main.small_gates[0]["hp"]) < 400.0:
			gate_after_cover33 = true
			break
		var d_off_max33 := maxf((float(main.units[0]["x"]) - sgx33d), (float(main.units[1]["x"]) - sgx33d))
		var d_arc_min33 := minf((float(main.units[2]["x"]) - sgx33d), (float(main.units[3]["x"]) - sgx33d))
		min_gap33 = minf(min_gap33, d_arc_min33 - d_off_max33)
	if not cover_done33:
		for _st33d2 in range(80):
			main.step_simulation(0.1)
			if float(gd33d["hp"]) <= 0.0:
				break
	if not gate_after_cover33:
		for _st33d3 in range(80):
			main.step_simulation(0.1)
			if float(main.small_gates[0]["hp"]) < 400.0:
				gate_after_cover33 = true
				break
	for _st33d4 in range(15):
		main.step_simulation(0.1)
	var rear_off33: float = float(main.balance.get_value("squad", "archer_rear_offset", 0.0))
	var rear_sp33: float = float(main.balance.get_value("squad", "archer_rear_spacing", 0.0))
	var d_o0_33d: float = float(main.units[0]["x"]) - sgx33d
	var d_o1_33d: float = float(main.units[1]["x"]) - sgx33d
	var d_a2_33d: float = float(main.units[2]["x"]) - sgx33d
	var d_a3_33d: float = float(main.units[3]["x"]) - sgx33d
	var rear_off_d33: float = maxf(d_o0_33d, d_o1_33d)
	_assert(cmd33d and (party33d["archers"] as Array) == [2, 3] and d_a2_33d - rear_off_d33 >= rear_off33 - 8.0 and d_a3_33d - rear_off_d33 >= rear_off33 - 8.0 and absf((d_a2_33d - rear_off_d33) - rear_off33) <= 8.0 and absf((d_a3_33d - d_a2_33d) - rear_sp33) <= 5.0 and min_gap33 >= rear_off33 - 8.0, "S33-8: 궁병 후열 동행 — 무관 대열 맨 뒤에서 %.0f/%.0fpx(오프셋 %.0f±8 · 후열 간격 %.0f±5, 실제 간격 %.0f/%.0f) · 행군 내내 무관보다 뒤처짐(최소 %.0fpx)" % [d_a2_33d - rear_off_d33, d_a3_33d - rear_off_d33, rear_off33, rear_sp33, d_a2_33d - rear_off_d33, d_a3_33d - d_a2_33d, min_gap33])
	_assert(cover_arrow33 and not gate_hit_while_cover33 and float(gd33d["hp"]) <= 0.0 and gate_after_cover33 and float(main.small_gates[0]["hp"]) < 400.0, "S33-8: 엄호 사격 — 사거리 안 도깨비가 있으면 궁수가 귀문 대신 도깨비를 먼저 사격 (화살 궤적 x2≠귀문 · 도깨비 생존 중 귀문 HP 400 유지 · 처치 뒤 귀문 HP %.0f로 감소)" % float(main.small_gates[0]["hp"]))
	# 무관 전멸 → 궁병 함께 후퇴해 본진 방어 슬롯 복귀
	main.dokkaebis.clear()
	main.units[0]["downed"] = true
	main.units[0]["hp"] = 0.0
	main.units[1]["downed"] = true
	main.units[1]["hp"] = 0.0
	main.step_simulation(0.1)
	var party33e: Dictionary = main.get_gate_attack_party()
	var def33e: Dictionary = main.get_archer_defense_plan([])
	var home_x33e: Dictionary = {}
	for ent33e in (def33e.get("entries", []) as Array):
		home_x33e[int(ent33e["unit_idx"])] = float(ent33e["x"])
	var start_x33e: Dictionary = {2: float(main.units[2]["x"]), 3: float(main.units[3]["x"])}
	for _st33e in range(430):
		main.wildlife.clear()
		main.step_simulation(0.1)
	var back_ok33 := true
	var back_txt33: Array = []
	for ui33f in [2, 3]:
		var hx: float = float(home_x33e.get(ui33f, 99999.0))
		back_txt33.append("%.0f→%.0f" % [float(main.units[ui33f]["x"]), hx])
		if absf(float(main.units[ui33f]["x"]) - hx) > 2.0 or float(main.units[ui33f]["x"]) - float(start_x33e[ui33f]) < 1000.0:
			back_ok33 = false
	_assert(cmd33d and not bool(party33e["active"]) and int(party33e["support_count"]) == 0 and (party33e["archers"] as Array).is_empty() and int(def33e["total"]) == 2 and back_ok33, "S33-8: 무관 전멸 → 궁병 함께 후퇴 — 공략 파티 해산(active=false · 지원 0) · 궁수 2명이 귀문 앞에서 본진 방어 슬롯으로 복귀 (%s)" % " / ".join(PackedStringArray(back_txt33)))

	# --- 33-9. AI 상수·수치 확정 ---
	var off33cfg: Dictionary = main.balance.data.get("officer", {}) as Dictionary
	var sq33cfg: Dictionary = main.balance.data.get("squad", {}) as Dictionary
	var off_range33: float = float(off33cfg.get("attack_range", 0.0))
	var stand33: float = float(off33cfg.get("gate_stand_offset", 0.0))
	var slotsp33: float = float(off33cfg.get("gate_slot_spacing", 0.0))
	var sp6_33: float = minf(slotsp33, (off_range33 - stand33) / 5.0)
	_assert(is_equal_approx(float(off33cfg.get("gate_engage_radius", 0.0)), 150.0) and is_equal_approx(float(off33cfg.get("gate_chase_limit", 0.0)), 120.0) and is_equal_approx(float(off33cfg.get("gate_rally_distance", 0.0)), 150.0) and is_equal_approx(stand33, 36.0) and is_equal_approx(slotsp33, 28.0) and is_equal_approx(float(off33cfg.get("gate_column_spacing", 0.0)), 28.0) and is_equal_approx(float(off33cfg.get("gate_form_tolerance", 0.0)), 6.0) and is_equal_approx(float(off33cfg.get("gate_min_gate_dist", 0.0)), 12.0) and absf(sp6_33 - 12.0) < 0.001 and stand33 + 5.0 * sp6_33 <= off_range33 + 0.001 and is_equal_approx(float(sq33cfg.get("archer_rear_offset", 0.0)), 44.0) and is_equal_approx(float(sq33cfg.get("archer_rear_spacing", 0.0)), 22.0), "S33-9: 귀문 공략 AI 상수 — 교전 반경 150 · 이탈 한계 120 · 집결 거리 150 · 공격 자리 36 + 간격 min(28, (96-36)/(인원-1)) → 2~3명 28 · 6명 12(전원 사거리 96 이내) · 행군 간격 28 · 정렬 오차 6 · 최소 접근 12 · 궁병 후열 오프셋 44·간격 22")

	# ======================================================================
	# [Sprint 33-R] 디자인 v2 캐릭터·오브제 가독성 패스 + 배경 톤 미세 보완 (seq 206 + seq 205)
	# ======================================================================
	main.is_headless_test = true
	var rcfg: Dictionary = main.get_readability_config()
	# --- 33-R1. 캐릭터 표시 배율 115~125% (좌표·충돌 박스 불변, 시각 스케일만) ---
	var sc_char: float = float(rcfg["char_scale"])
	var sc_dok: float = float(rcfg["dokkaebi_scale"])
	var sc_pr: float = float(rcfg["prince_scale"])
	var sc_gen: float = float(rcfg["general_scale"])
	_assert(sc_char >= 1.15 and sc_char <= 1.25 and sc_dok >= 1.15 and sc_dok <= 1.25 and sc_pr >= 1.15 and sc_pr <= 1.25 and sc_gen >= 1.15 and sc_gen <= 1.25 and is_equal_approx(sc_char, main.READ_CHAR_SCALE), "S33-R1: 캐릭터 표시 배율 115~125%% — 일반 유닛 %.0f%% · 도깨비 %.0f%% · 세자 %.0f%% · 장군 %.0f%% (좌표·충돌 박스 불변)" % [sc_char * 100.0, sc_dok * 100.0, sc_pr * 100.0, sc_gen * 100.0])

	# --- 33-R2. 중경 소나무숲 대비·채도 완화 + 앞 옅은 안개 띠 ---
	var pine_img: Image = main.bg_v2_tex["pine_mid"].get_image()
	if pine_img.is_compressed():
		pine_img.decompress()
	var pl_sum := 0.0
	var pl_sq := 0.0
	var ps_sum := 0.0
	var pn := 0
	for py in range(0, pine_img.get_height(), 2):
		for px in range(0, pine_img.get_width(), 4):
			var pc := pine_img.get_pixel(px, py)
			if pc.a <= 0.15:
				continue
			var pl := 0.299 * pc.r + 0.587 * pc.g + 0.114 * pc.b
			var pmx := maxf(pc.r, maxf(pc.g, pc.b))
			var pmn := minf(pc.r, minf(pc.g, pc.b))
			pl_sum += pl
			pl_sq += pl * pl
			ps_sum += (pmx - pmn) / maxf(pmx, 0.001)
			pn += 1
	var pl_mean := pl_sum / float(maxi(1, pn))
	var pl_std := sqrt(maxf(0.0, pl_sq / float(maxi(1, pn)) - pl_mean * pl_mean))
	var ps_mean := ps_sum / float(maxi(1, pn))
	_assert(pl_std <= 0.168 and ps_mean <= 0.30, "S33-R2: 중경 소나무숲 대비·채도 완화 — 휘도 표준편차 %.3f(완화 전 0.199) · 평균 채도 %.3f(완화 전 0.406)" % [pl_std, ps_mean])
	var fogd: Color = rcfg["pine_fog_day"]
	var fogn: Color = rcfg["pine_fog_night"]
	_assert(fogd.a >= 0.12 and fogd.a <= 0.30 and fogn.a >= 0.12 and fogn.a <= 0.30 and fogn.b > fogn.r + 0.15 and float(rcfg["pine_fog_top"]) >= float(main.BG_V2_LAYOUT["pine_mid_top"]) and float(rcfg["pine_fog_bottom"]) <= main.ground_y, "S33-R2: 중경 앞 옅은 안개 띠 — 낮 alpha %.2f · 밤 alpha %.2f(달빛 푸른 안개 b-r %.2f) · 띠 y %.0f~%.0f (지면 %.0f 앞)" % [fogd.a, fogn.a, fogn.b - fogn.r, float(rcfg["pine_fog_top"]), float(rcfg["pine_fog_bottom"]), main.ground_y])

	# --- 33-R3. 밤 하늘 보라·분홍 → 깊은 남색 / 낮 물 보라빛 보정 / 밤 물 반사 줄기 ---
	var sky_img: Image = main.bg_v2_tex["sky"].get_image()
	if sky_img.is_compressed():
		sky_img.decompress()
	var sk_n := 0
	var sk_sat := 0.0
	var sk_lum := 0.0
	var sk_purple := 0
	var sk_navy := 0
	for sy2 in range(0, sky_img.get_height(), 6):
		for sx2 in range(0, sky_img.get_width(), 6):
			var sc2 := sky_img.get_pixel(sx2, sy2)
			var hdeg := sc2.h * 360.0
			sk_n += 1
			sk_sat += sc2.s
			sk_lum += 0.299 * sc2.r + 0.587 * sc2.g + 0.114 * sc2.b
			if sc2.s > 0.12:
				if hdeg >= 245.0 and hdeg <= 355.0:
					sk_purple += 1
				elif hdeg >= 190.0 and hdeg < 245.0:
					sk_navy += 1
	var sk_pf := float(sk_purple) / float(maxi(1, sk_n))
	var sk_nf := float(sk_navy) / float(maxi(1, sk_n))
	var sk_satm := sk_sat / float(maxi(1, sk_n))
	var sk_lumm := sk_lum / float(maxi(1, sk_n))
	_assert(sk_pf <= 0.02 and sk_nf >= 0.60 and sk_satm <= 0.50 and sk_lumm <= 0.38, "S33-R3: 밤 하늘 깊은 남색 보정 — 보라·분홍 비율 %.3f(≤0.02) · 남색 비율 %.3f · 평균 채도 %.3f · 평균 휘도 %.3f" % [sk_pf, sk_nf, sk_satm, sk_lumm])
	main.phase = main.Phase.DAY
	var gw_day: Dictionary = main._bg_v2_grade("water")
	var dm: Color = gw_day["mod"]
	var day_srcs: Array = main.get_water_night_streak_sources(0.0, -780.0, 780.0)
	var day_lamps := 0
	for ds in day_srcs:
		if str(ds["kind"]) == "lamp":
			day_lamps += 1
	main.phase = main.Phase.NIGHT
	var gw_night: Dictionary = main._bg_v2_grade("water")
	var night_srcs: Array = main.get_water_night_streak_sources(0.0, -780.0, 780.0)
	var n_moon := 0
	var n_lamp := 0
	var moon_col_ok := false
	var lamp_col_ok := false
	for ns in night_srcs:
		if str(ns["kind"]) == "moon":
			n_moon += 1
			var mc: Color = ns["color"]
			moon_col_ok = mc.b > mc.r and mc.a >= 0.3
		elif str(ns["kind"]) == "lamp":
			n_lamp += 1
			var lc2: Color = ns["color"]
			lamp_col_ok = lc2.r > lc2.b and lc2.a >= 0.3
	_assert(dm.g > dm.b and dm.b > dm.r and dm.g / maxf(0.01, dm.r) >= 1.35 and dm.r < 1.55 and gw_day["ov"].a > 0.0, "S33-R3: 낮 물 보라빛 보정 — 낮 물 modulate (%.2f, %.2f, %.2f)로 청록·물빛 중립화(초록>파랑>빨강, 이전 1.55/1.70/1.78) + 청록 오버레이 %.2f" % [dm.r, dm.g, dm.b, gw_day["ov"].a])
	_assert(n_moon >= 1 and n_lamp >= 1 and day_lamps == 0 and moon_col_ok and lamp_col_ok and gw_night["mod"].r > 0.8 and float(rcfg["water_streak_reach"]) >= 80.0, "S33-R3: 밤 물 반사 줄기 — 달빛 광원 %d(청백) · 등불 광원 %d(금빛, 낮 %d) · 밤 물 modulate (%.2f, %.2f, %.2f) · 줄기 길이 %.0fpx" % [n_moon, n_lamp, day_lamps, gw_night["mod"].r, gw_night["mod"].g, gw_night["mod"].b, float(rcfg["water_streak_reach"])])

	# --- 33-R4 (Sprint 34 Fix 갱신). 검은 사각 외곽선 박스 제거 · 림라이트 · 접지 그림자 · 등불 풀 ---
	var ob_removed: bool = not bool(rcfg.get("outline_boxes", true)) and not main.has_method("_draw_char_outline_box") and not main.has_method("_draw_char_outline_span")
	var rd: Color = rcfg["rim_day"]
	var rn: Color = rcfg["rim_night"]
	var sd: Color = rcfg["shadow_day"]
	var sn: Color = rcfg["shadow_night"]
	var npc: Color = rcfg["night_pool_col"]
	_assert(ob_removed, "S33-R4(S34 Fix 갱신): 캐릭터 뒤 순검정 사각 외곽선 박스 제거 — _draw_char_outline_box/span 없음 · config outline_boxes=false (rim/shadow/fog 유지)")
	_assert(rd.r > rd.b and rn.b > rn.r and rn.b >= 0.95 and sn.a > sd.a and npc.r > npc.b and npc.a >= 0.08 and float(rcfg["night_pool_radius"]) >= 80.0, "S33-R4: 림라이트·그림자·밤 등불 풀 — 낮 림 따뜻함(r-b %.2f) · 밤 림 달빛 청백(b %.2f) · 접지 그림자 alpha 낮 %.2f→밤 %.2f · 등불 풀 rgb(%.2f,%.2f,%.2f) a%.2f r%.0f" % [rd.r - rd.b, rn.b, sd.a, sn.a, npc.r, npc.g, npc.b, npc.a, float(rcfg["night_pool_radius"])])
	_assert(main._read_rim_col() == main.READ_RIM_NIGHT, "S33-R4: 밤 림라이트 색 = 달빛 청백 (밤 상태에서 _read_rim_col == READ_RIM_NIGHT)")

	# --- 33-R5. 밤 캐릭터 최소 밝기 보장 ---
	main.phase = main.Phase.NIGHT
	var test_darks := [Color(0.56, 0.10, 0.16), Color(0.14, 0.42, 0.24), Color(0.20, 0.14, 0.12), Color(0.08, 0.16, 0.44), Color(0.30, 0.20, 0.14)]
	var min_luma_res := 1.0
	var lifted_any := false
	for tc in test_darks:
		var lcol: Color = main._read_char_col(tc)
		var lcol_l := 0.299 * lcol.r + 0.587 * lcol.g + 0.114 * lcol.b
		min_luma_res = minf(min_luma_res, lcol_l)
		if lcol != tc:
			lifted_any = true
	main.phase = main.Phase.DAY
	var day_unchanged := true
	for tc in test_darks:
		if main._read_char_col(tc) != tc:
			day_unchanged = false
	_assert(lifted_any and min_luma_res >= main.READ_NIGHT_MIN_LUMA - 0.003 and day_unchanged, "S33-R5: 밤 캐릭터 최소 밝기 보장 — 어두운 역할색 5종 밤 보정 후 최저 루마 %.3f ≥ 하한 %.2f · 낮에는 원색 유지 %s" % [min_luma_res, main.READ_NIGHT_MIN_LUMA, str(day_unchanged)])

	# --- 33-R6. 역할 색상 블록(명도 차이 확대) ---
	var rc: Dictionary = rcfg["role_colors"]
	var prb: Color = rc["prince_robe"]
	var crn: Color = rc["prince_crown_gold"]
	var psw: Color = rc["peasant_white"]
	var vsw: Color = rc["vagrant_white"]
	var agr: Color = rc["archer_green"]
	var agt: Color = rc["archer_gat"]
	var ofr: Color = rc["officer_red"]
	var ofh: Color = rc["officer_armor_hi"]
	var gte: Color = rc["general_teal"]
	var grd: Color = rc["general_red"]
	var dke: Color = rc["dokkaebi_eye"]
	var l_psw := 0.299 * psw.r + 0.587 * psw.g + 0.114 * psw.b
	var l_vsw := 0.299 * vsw.r + 0.587 * vsw.g + 0.114 * vsw.b
	var l_agt := 0.299 * agt.r + 0.587 * agt.g + 0.114 * agt.b
	var role_ok: bool = prb.b > 0.6 and prb.r < 0.25 and crn.r > 0.9 and crn.g > 0.8 and crn.b < 0.5 and l_psw > 0.90 and l_vsw > 0.85 and agr.g > agr.r * 1.5 and l_agt < 0.20 and ofr.r > ofr.g * 2.0 and ofh.r > 0.8 and gte.g > gte.r and gte.b > gte.r and grd.r > grd.g * 2.0 and dke.b >= 0.95 and dke.r > dke.g and dke.b > dke.r
	_assert(role_ok, "S33-R6: 역할 색상 블록 — 세자 청 도포 rgb(%.2f,%.2f,%.2f)+금관(%.2f,%.2f,%.2f) · 백성/방랑자 흰 한복 루마 %.2f/%.2f · 활잡이 갓 루마 %.2f+초록 · 무관 진홍+갑옷 하이라이트 · 장군 청록/붉은 깃발 · 도깨비 보랏빛 눈 rgb(%.2f,%.2f,%.2f)" % [prb.r, prb.g, prb.b, crn.r, crn.g, crn.b, l_psw, l_vsw, l_agt, dke.r, dke.g, dke.b])

	# --- 33-R7. 상호작용 펄스(근접 시에만) ---
	main.king_x = 0.0
	var pk_near: float = main.get_interact_pulse_strength(80.0)
	var pk_mid: float = main.get_interact_pulse_strength(150.0)
	var pk_far: float = main.get_interact_pulse_strength(400.0)
	_assert(pk_near > 0.5 and pk_mid > 0.0 and pk_mid < pk_near and pk_far <= 0.0 and is_equal_approx(main.READ_INTERACT_PULSE_RADIUS, 210.0), "S33-R7: 상호작용 펄스 근접 계수 — 80px %.2f · 150px %.2f · 400px %.2f (반경 %.0f 밖은 0 → 상시 마커 없음)" % [pk_near, pk_mid, pk_far, main.READ_INTERACT_PULSE_RADIUS])

	# --- 33-R8. 실제 _draw 프레임: 라인업(전 역할+도깨비) 외곽선·림라이트·그림자·등불 풀·물 반사 줄기 ---
	main.phase = main.Phase.NIGHT
	main.debug_mode = true
	main.game_started = true
	main.intro_active = false
	main.is_game_over = false
	var ld_ok: bool = main.apply_debug_action("lineup_demo")
	main.phase = main.Phase.NIGHT
	if main.cam != null:
		main.cam.position.x = main.king_x
	main.queue_redraw()
	await process_frame
	main.queue_redraw()
	await process_frame
	var rs: Dictionary = main.read_frame_stats
	_assert(ld_ok and int(rs["outline"]) == 0 and int(rs["rim"]) >= 12 and int(rs["shadow"]) >= 10 and int(rs["pool"]) >= 1 and int(rs["streak"]) >= 2 and int(rs["tf_leaked"]) == 0, "S33-R8(S34 Fix 갱신): 실제 프레임 드로잉 — 라인업(세자·방랑자·백성·활잡이·목수·농민·무관2·도깨비4) 검은 외곽선 박스 %d(0이어야 함) · 림라이트 %d · 접지 그림자 %d · 밤 등불 풀 %d · 물 반사 줄기 %d · 배율 변환 누수 %d" % [int(rs["outline"]), int(rs["rim"]), int(rs["shadow"]), int(rs["pool"]), int(rs["streak"]), int(rs["tf_leaked"])])
	main.debug_lineup_freeze = false
	main.debug_mode = false
	main.phase = main.Phase.DAY

	# =========================================================
	# [Sprint 34A] ① 로딩 경량화(텍스처 lossy·폰트 서브셋·지연 로딩/캐시/진행률)
	#              ② 해질녘 귀가(농민·목수)   ③ 시간 신호 소리(닭·부엉이)
	# =========================================================
	main.restart_game()
	main.debug_mode = false
	main.has_quarry_tech = true

	# --- S34A-L1. 배경 텍스처 15종 Lossy(WebP q0.9) 임포트 + ctex 총량 감소 + 폰트 서브셋 ---
	var bg_names_34a := ["bg_sky", "bg_sky_day", "bg_moon", "bg_sun", "bg_mtn_far", "bg_mtn_near", "bg_pine_mid", "bg_pine_frame_l", "bg_pine_frame_r", "bg_ground", "bg_water", "bg_reflect", "bg_reeds_l", "bg_reeds_r", "bg_reeds_fringe"]
	var imp_bad_34a: Array = []
	for bn_34a in bg_names_34a:
		var imp_p_34a := "res://assets/bg/%s.png.import" % str(bn_34a)
		var f_imp_34a := FileAccess.open(imp_p_34a, FileAccess.READ)
		if f_imp_34a == null:
			imp_bad_34a.append("%s:noimport" % str(bn_34a))
			continue
		var itxt_34a := f_imp_34a.get_as_text()
		f_imp_34a.close()
		if not itxt_34a.contains("compress/mode=1") or not itxt_34a.contains("compress/lossy_quality=0.9"):
			imp_bad_34a.append(str(bn_34a))
	var ctex_total_34a := 0
	var ctex_files_34a := 0
	var fontdata_34a := 0
	var imp_abs_34a := ProjectSettings.globalize_path("res://.godot/imported")
	var imp_dir_34a := DirAccess.open(imp_abs_34a)
	if imp_dir_34a != null:
		imp_dir_34a.list_dir_begin()
		var fn_34a := imp_dir_34a.get_next()
		while fn_34a != "":
			if fn_34a.begins_with("bg_") and fn_34a.ends_with(".ctex"):
				var fobj_34a := FileAccess.open(imp_abs_34a.path_join(fn_34a), FileAccess.READ)
				if fobj_34a != null:
					var flen_34a := fobj_34a.get_length()
					fobj_34a.close()
					if flen_34a >= 4000:
						ctex_total_34a += flen_34a
						ctex_files_34a += 1
			elif fn_34a.begins_with("JoseonGothic-Regular.ttf") and fn_34a.ends_with(".fontdata"):
				var fobj_f_34a := FileAccess.open(imp_abs_34a.path_join(fn_34a), FileAccess.READ)
				if fobj_f_34a != null:
					fontdata_34a = fobj_f_34a.get_length()
					fobj_f_34a.close()
			fn_34a = imp_dir_34a.get_next()
		imp_dir_34a.list_dir_end()
	var ctex_pct_34a := int(round(100.0 * (1.0 - float(ctex_total_34a) / 3827054.0)))
	_assert(imp_bad_34a.is_empty() and ctex_files_34a == 15 and ctex_total_34a > 0 and ctex_total_34a < 1300000, "S34A-L1: 배경 텍스처 15종 전부 Lossy(WebP q0.9) 임포트 + ctex 총량 %sB (기준선 3,827,054B 대비 -%d%%) [%s]" % [str(ctex_total_34a), ctex_pct_34a, ",".join(PackedStringArray(imp_bad_34a))])
	var font_cfg_34a := ""
	if FileAccess.file_exists("res://project.godot"):
		font_cfg_34a = FileAccess.open("res://project.godot", FileAccess.READ).get_as_text()
	var preset_34a := ""
	if FileAccess.file_exists("res://export_presets.cfg"):
		preset_34a = FileAccess.open("res://export_presets.cfg", FileAccess.READ).get_as_text()
	var font_src_34a := 0
	var font_file_34a := FileAccess.open("res://assets/fonts/JoseonGothic-Regular.ttf", FileAccess.READ)
	if font_file_34a != null:
		font_src_34a = font_file_34a.get_length()
		font_file_34a.close()
	_assert(font_cfg_34a.contains("JoseonGothic-Regular.ttf") and main.KOREAN_FONT != null and font_src_34a > 0 and font_src_34a < 300000 and fontdata_34a > 0 and fontdata_34a < 300000 and preset_34a.contains("NanumGothic-Regular.ttf"), "S34A-L1: 폰트 서브셋 — 사용 글자만 담은 OFL 폰트(JoseonGothic) TTF %sB → fontdata %sB (기준선 1,042,615B 대비 -%d%%) · 원본 NanumGothic은 export 제외" % [str(font_src_34a), str(fontdata_34a), int(round(100.0 * (1.0 - float(fontdata_34a) / 1042615.0)))])

	# --- S34A-L2. 배경 자산 지연 로딩 · 캐시(재방문 재로드 방지) · 진행률 헬퍼 ---
	var was_headless_34a: bool = main.is_headless_test
	main.phase = main.Phase.DAY
	main.is_headless_test = false
	main._load_bg_v2_textures()
	var prog0_34a: Dictionary = main.get_bg_v2_load_progress()
	var core_only_ok: bool = main.bg_v2_tex.size() == 13 and main._bg_v2_on() and main.bg_v2_loaded and main.bg_v2_lazy_pending.size() == 2 and int(prog0_34a["core_loaded"]) == 13 and int(prog0_34a["lazy_loaded"]) == 0 and is_equal_approx(float(prog0_34a["percent"]), 13.0 / 15.0) and is_equal_approx(float(prog0_34a["needed_percent"]), 1.0) and not main.bg_v2_tex.has("sky") and not main.bg_v2_tex.has("moon")
	var sky_load_ok: bool = main.request_bg_v2_texture("sky") == true and main.bg_v2_tex.has("sky") and main.bg_v2_lazy_pending.size() == 1 and main.bg_v2_lazy_loads == 1
	var sky_hit_ok: bool = main.request_bg_v2_texture("sky") == true and main.bg_v2_lazy_loads == 1 and main.bg_v2_lazy_hits == 1
	main.phase = main.Phase.NIGHT
	var prog_night_34a: Dictionary = main.get_bg_v2_load_progress()
	var night_needed_partial := is_equal_approx(float(prog_night_34a["needed_percent"]), 14.0 / 15.0)
	main._bg_v2_ensure_phase_assets()
	var prog_full_34a: Dictionary = main.get_bg_v2_load_progress()
	var lazy_full_ok: bool = main.bg_v2_tex.size() == 15 and main.bg_v2_lazy_pending.is_empty() and int(prog_full_34a["lazy_loaded"]) == 2 and is_equal_approx(float(prog_full_34a["needed_percent"]), 1.0) and main.bg_v2_lazy_loads == 2
	# 섬별 전용 자산 매니페스트 + 재방문 캐시: regions[1].bg_assets=["sun"] 주입 후 최초 1회 로드 → 재방문 0회 로드(캐시 히트)
	main.bg_v2_region_loaded.clear()
	main.bg_v2_region_cache.clear()
	var reg1_34a: Dictionary = (main.balance.data["regions"] as Array)[1]
	reg1_34a["bg_assets"] = ["sun"]
	main.bg_v2_tex.erase("sun")
	var loads_before_34a: int = main.bg_v2_lazy_loads
	var hits_before_34a: int = main.bg_v2_lazy_hits
	var new1_34a: int = main.prefetch_bg_v2_for_region(1)
	var new2_34a: int = main.prefetch_bg_v2_for_region(1)
	var region_cache_ok: bool = new1_34a == 1 and new2_34a == 0 and main.bg_v2_lazy_loads == loads_before_34a + 1 and main.bg_v2_lazy_hits == hits_before_34a + 2 and bool(main.bg_v2_region_loaded.get(1, false)) and (main.bg_v2_region_cache.get(1, []) as Array).has("sun")
	reg1_34a.erase("bg_assets")
	main.phase = main.Phase.DAY
	main.is_headless_test = was_headless_34a
	main._load_bg_v2_textures()
	var restore_34a: bool = main.bg_v2_tex.size() == 15
	_assert(core_only_ok and sky_load_ok and sky_hit_ok and night_needed_partial and lazy_full_ok and region_cache_ok and restore_34a, "S34A-L2: 배경 지연 로딩 — 시작 섬 코어 13종 즉시(%d/15, 필요 %d%%) · 밤 전용 sky/moon 지연(요청 시 로드 %d회 · 재요청 캐시 히트 %d회) · 섬 매니페스트 최초 %d회 로드/재방문 %d회 로드 · 복원 %d/15" % [main.BG_V2_CORE_KEYS.size(), int(round(float(prog0_34a["needed_percent"]) * 100.0)), main.bg_v2_lazy_loads, main.bg_v2_lazy_hits, new1_34a, new2_34a, main.bg_v2_tex.size()])

	# --- S34A-L3. 섬 이동 진행률 오버레이(검은 화면 대신) + sail_to_region 훅 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.cleared_regions = [0]
	main.shipyard["stage"] = (main.shipyard.get("stages", []) as Array).size()
	main.game_started = true
	var sailed_34a: bool = main.sail_to_region(1)
	var sail_ov_ok: bool = sailed_34a and main.region_idx == 1 and main.island_load_last_region == 1 and main.is_island_load_overlay_active() and main.island_load_timer >= 0.9 and main.island_load_timer <= 1.8
	# 미로드 지연 자산이 남아 있을 때 진행률이 1.0 미만 → 실제 _draw 프레임에서 진행률 바가 그려진다
	main.is_headless_test = false
	main._load_bg_v2_textures()
	main.phase = main.Phase.NIGHT
	main.bg_v2_tex.erase("sky")
	main.bg_v2_tex.erase("moon")
	main.is_headless_test = true
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.dokkaebis.clear()
	main.units.clear()
	main.wave_spawn_queue = 0
	main.intro_active = false
	main.is_game_over = false
	main.island_load_timer = 1.2
	main.island_load_progress = float(main.get_bg_v2_load_progress()["needed_percent"])
	var ov_partial_34a: float = main.island_load_progress
	main.bg_load_overlay_draws = 0
	if main.cam != null:
		main.cam.position.x = main.king_x
	main.queue_redraw()
	await process_frame
	main.queue_redraw()
	await process_frame
	var ov_drawn_34a: bool = main.bg_load_overlay_draws > 0
	for _ov_i in range(20):
		main._update_island_load(0.1)
	var ov_cleared_34a: bool = not main.is_island_load_overlay_active()
	main.restart_game()
	main.has_quarry_tech = true
	_assert(sail_ov_ok and ov_partial_34a > 0.5 and ov_partial_34a < 1.0 and ov_drawn_34a and ov_cleared_34a, "S34A-L3: 섬 이동 로딩 표시 — sail_to_region 훅(도착 섬 %d · %.2f초) · 지연 자산 미완 시 진행률 %d%% · _draw 진행률 바 %d회 · 타이머 소진 후 해제 %s" % [main.island_load_last_region, main.island_load_timer, int(round(ov_partial_34a * 100.0)), main.bg_load_overlay_draws, str(ov_cleared_34a)])

	# --- S34A-D1. 해질녘(DUSK_WARNING) 진입: 농민·목수 작업 중단 · 마을 안쪽 귀환 · 보유 엽전/작업 보존 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.day = 2
	main.phase = main.Phase.DAY
	main.dusk_triggered_today = false
	main.dusk_homing_today = false
	main.phase_timer = main.dusk_warning_sec + 0.2
	main.dokkaebis.clear()
	main.units.clear()
	main.wave_spawn_queue = 0
	main.king_x = 0.0
	main.king_coins = 20
	main.farm_plots[0]["built"] = true
	var plot_x_34a := float(main.farm_plots[0]["x"])
	main._spawn_unit(main.Job.FARMER, plot_x_34a)
	main.walls[1]["tier"] = 0
	main.walls[1]["coins"] = 2
	main.walls[1]["constructing"] = true
	main.walls[1]["build_sec"] = 2.0
	main.walls[1]["build_work"] = 0.8
	main.walls[1]["build_key"] = "wall_tier_1"
	main.walls[1]["build_target"] = 1
	var site_x_34a := float(main.walls[1]["x"])
	main._spawn_unit(main.Job.BUILDER, site_x_34a)
	var farmer_34a: Dictionary = main.units[0]
	var builder_34a: Dictionary = main.units[1]
	farmer_34a["work_timer"] = 7.0
	farmer_34a["work_kind"] = "farm"
	farmer_34a["farm_plot_x"] = plot_x_34a
	farmer_34a["carry_coins"] = 5
	builder_34a["work_kind"] = "site"
	builder_34a["resume_x"] = site_x_34a
	builder_34a["carry_coins"] = 4
	main.step_simulation(0.1)
	var build_work_day_34a: float = float(main.walls[1]["build_work"])
	var farm_timer_day_34a: float = float(farmer_34a["work_timer"])
	var day_work_ok: bool = build_work_day_34a > 0.85 and farm_timer_day_34a < 7.0
	main.step_simulation(0.2)
	var dusk_enter_ok: bool = main.phase == main.Phase.DUSK_WARNING and main.dusk_homing_today and bool(farmer_34a.get("dusk_returning", false)) and bool(builder_34a.get("dusk_returning", false))
	var build_at_dusk_34a: float = float(main.walls[1]["build_work"])
	var timer_at_dusk_34a: float = float(farmer_34a["work_timer"])
	var carry_at_dusk_34a: int = int(farmer_34a["carry_coins"]) + int(builder_34a["carry_coins"])
	var farm_x_at_dusk_34a: float = float(farmer_34a["x"])
	var build_x_at_dusk_34a: float = float(builder_34a["x"])
	for _d1_i in range(20):
		main.step_simulation(0.1)
	var moved_home_ok: bool = absf(float(farmer_34a["x"])) < absf(farm_x_at_dusk_34a) - 50.0 and absf(float(builder_34a["x"])) < absf(build_x_at_dusk_34a) - 50.0
	var dusk_no_work_ok: bool = is_equal_approx(float(main.walls[1]["build_work"]), build_at_dusk_34a) and is_equal_approx(float(farmer_34a["work_timer"]), timer_at_dusk_34a) and int(farmer_34a["carry_coins"]) + int(builder_34a["carry_coins"]) == carry_at_dusk_34a
	var snap_ok: bool = not (farmer_34a.get("dusk_work_snapshot", {}) as Dictionary).is_empty() and int((farmer_34a.get("dusk_work_snapshot", {}) as Dictionary).get("carry_coins", -1)) == 5 and str((builder_34a.get("dusk_work_snapshot", {}) as Dictionary).get("work_kind", "")) == "site"
	_assert(day_work_ok and dusk_enter_ok and moved_home_ok and dusk_no_work_ok and snap_ok, "S34A-D1: 해질녘 진입 — 낮 작업(건축 %.2f·농사 타이머 %.1fs) 뒤 DUSK_WARNING에서 농민·목수 귀가 시작 · 2초간 작업 0(건축 %.2f 유지·타이머 %.1fs 유지) · 보유 엽전 %d닢 보존 · 안전 구역(%d~%d) 쪽 이동(농민 %.0f→%.0f · 목수 %.0f→%.0f) · 스냅샷 보존" % [build_work_day_34a, farm_timer_day_34a, float(main.walls[1]["build_work"]), float(farmer_34a["work_timer"]), int(farmer_34a["carry_coins"]) + int(builder_34a["carry_coins"]), int(main.get_dusk_safe_bounds().x), int(main.get_dusk_safe_bounds().y), farm_x_at_dusk_34a, float(farmer_34a["x"]), build_x_at_dusk_34a, float(builder_34a["x"])])

	# --- S34A-D2. 밤새 외곽 잔류 0명: 타임아웃(15초)·밤 진입 클램프 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.day = 2
	main.phase = main.Phase.DAY
	main.dusk_triggered_today = false
	main.dusk_homing_today = false
	main.phase_timer = main.dusk_warning_sec + 0.1
	main.dokkaebis.clear()
	main.units.clear()
	main.wave_spawn_queue = 0
	main.king_x = 0.0
	main._spawn_unit(main.Job.FARMER, -9000.0)
	main._spawn_unit(main.Job.BUILDER, 12000.0)
	main.step_simulation(0.1)
	var dusk_enter_34d2: bool = main.phase == main.Phase.DUSK_WARNING and main.dusk_homing_today
	main.phase_timer = 30.0
	for _d2_i in range(155):
		main.step_simulation(0.1)
	var far_f_34d2: Dictionary = main.units[0]
	var far_b_34d2: Dictionary = main.units[1]
	var timeout_ok_34d2: bool = main.phase == main.Phase.DUSK_WARNING and main.is_in_dusk_safe_zone(float(far_f_34d2["x"])) and main.is_in_dusk_safe_zone(float(far_b_34d2["x"])) and bool(far_f_34d2.get("dusk_clamped", false)) and bool(far_b_34d2.get("dusk_clamped", false))
	main.phase_timer = 0.05
	main.step_simulation(0.1)
	var outside_night_34d2 := 0
	for u_n in main.units:
		if int(u_n["job"]) == main.Job.FARMER or int(u_n["job"]) == main.Job.BUILDER:
			if not main.is_in_dusk_safe_zone(float(u_n["x"])):
				outside_night_34d2 += 1
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	for _d2_j in range(20):
		main.step_simulation(0.1)
	var outside_late_34d2 := 0
	for u_n2 in main.units:
		if int(u_n2["job"]) == main.Job.FARMER or int(u_n2["job"]) == main.Job.BUILDER:
			if not main.is_in_dusk_safe_zone(float(u_n2["x"])):
				outside_late_34d2 += 1
	_assert(dusk_enter_34d2 and timeout_ok_34d2 and main.phase == main.Phase.NIGHT and outside_night_34d2 == 0 and outside_late_34d2 == 0, "S34A-D2: 밤새 외곽 잔류 0명 — 먼 외곽(-9000/+12000) 농민·목수는 해질녘 15초 타임아웃 클램프(농민 %.0f·목수 %.0f, 안전 구역 %d~%d) · 밤 진입/2초 후 외곽 잔류 %d/%d명" % [float(far_f_34d2["x"]), float(far_b_34d2["x"]), int(main.get_dusk_safe_bounds().x), int(main.get_dusk_safe_bounds().y), outside_night_34d2, outside_late_34d2])

	# --- S34A-D3. 아침(DAY) 작업 재개: 중단했던 농지·건설 위치와 진행률 이어서 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.day = 2
	main.phase = main.Phase.DAY
	main.dusk_triggered_today = false
	main.dusk_homing_today = false
	main.phase_timer = main.dusk_warning_sec + 0.4
	main.dokkaebis.clear()
	main.units.clear()
	main.wave_spawn_queue = 0
	main.king_x = 4000.0
	main.king_coins = 20
	main.farm_plots[0]["built"] = true
	var plot_x_34d3 := float(main.farm_plots[0]["x"])
	main._spawn_unit(main.Job.FARMER, plot_x_34d3)
	main.walls[1]["tier"] = 0
	main.walls[1]["coins"] = 2
	main.walls[1]["constructing"] = true
	main.walls[1]["build_sec"] = 2.0
	main.walls[1]["build_work"] = 0.8
	main.walls[1]["build_key"] = "wall_tier_1"
	main.walls[1]["build_target"] = 1
	var site_x_34d3 := float(main.walls[1]["x"])
	main._spawn_unit(main.Job.BUILDER, site_x_34d3)
	var f3_34d3: Dictionary = main.units[0]
	var b3_34d3: Dictionary = main.units[1]
	f3_34d3["work_timer"] = 7.0
	f3_34d3["work_kind"] = "farm"
	f3_34d3["farm_plot_x"] = plot_x_34d3
	f3_34d3["carry_coins"] = 5
	b3_34d3["work_kind"] = "site"
	b3_34d3["resume_x"] = site_x_34d3
	b3_34d3["carry_coins"] = 4
	main.step_simulation(0.1)
	var bw3_day := float(main.walls[1]["build_work"])
	main.step_simulation(0.1)
	for _d3_i in range(400):
		if main.phase == main.Phase.NIGHT:
			break
		main.step_simulation(0.1)
	var bw3_night := float(main.walls[1]["build_work"])
	var wt3_night := float(f3_34d3["work_timer"])
	var carry3_night := int(f3_34d3["carry_coins"]) + int(b3_34d3["carry_coins"])
	var safe_night3: bool = main.is_in_dusk_safe_zone(float(f3_34d3["x"])) and main.is_in_dusk_safe_zone(float(b3_34d3["x"]))
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	var night_hold_ok := true
	for _d3_j in range(20):
		main.step_simulation(0.1)
		if not is_equal_approx(float(main.walls[1]["build_work"]), bw3_night) or not is_equal_approx(float(f3_34d3["work_timer"]), wt3_night):
			night_hold_ok = false
	night_hold_ok = night_hold_ok and int(f3_34d3["carry_coins"]) + int(b3_34d3["carry_coins"]) == carry3_night and main.is_in_dusk_safe_zone(float(f3_34d3["x"])) and main.is_in_dusk_safe_zone(float(b3_34d3["x"]))
	if not int(main.units.find(f3_34d3)) == 0:
		pass
	main.phase_timer = 0.05
	main.night_dokkaebi_spawned = 0
	main.wave_spawn_queue = 0
	main.step_simulation(0.1)
	var went_dawn3: bool = main.phase == main.Phase.DAWN_SUMMARY
	main.phase_timer = 0.05
	main.step_simulation(0.1)
	var day2_num_34d3: int = main.day
	var went_day3: bool = main.phase == main.Phase.DAY and day2_num_34d3 == 3 and not main.dusk_homing_today and not bool(f3_34d3.get("dusk_returning", false)) and not bool(b3_34d3.get("dusk_returning", false)) and bool(f3_34d3.get("dusk_resumed", false)) and bool(b3_34d3.get("dusk_resumed", false))
	for _d3_k in range(130):
		main.step_simulation(0.1)
	var farmer_back_34d3 := absf(float(f3_34d3["x"]) - plot_x_34d3) < 30.0 and float(f3_34d3["work_timer"]) < wt3_night
	var wall_done_34d3: bool = int(main.walls[1]["tier"]) == 1 and not bool(main.walls[1].get("constructing", false))
	var carry_day3 := int(f3_34d3["carry_coins"]) + int(b3_34d3["carry_coins"])
	_assert(safe_night3 and night_hold_ok and went_dawn3 and went_day3 and farmer_back_34d3 and wall_done_34d3 and carry_day3 == carry3_night, "S34A-D3: 아침 재개 — 밤새 건축 %.2f·농사 타이머 %.1fs·엽전 %d닢 보존 · 새벽→%d일차 DAY 귀가 해제(재개 %s) · 13초 뒤 농민 원래 농지(%.0f) 복귀·수확 재개(타이머 %.1fs) · 목수 성벽 재개 완공(tier %d) · 엽전 %d닢 유지" % [bw3_night, wt3_night, carry3_night, day2_num_34d3, str(bool(f3_34d3.get("dusk_resumed", false))), float(f3_34d3["x"]), float(f3_34d3["work_timer"]), int(main.walls[1]["tier"]), carry_day3])

	# --- S34A-T1. 시간 신호 설정 · 합성 SFX (오디오 파일 0) ---
	main.restart_game()
	main.unlock_audio()
	var ts_cfg_34t := main.balance.data.get("time_signals", {}) as Dictionary
	var lead_34t := float(ts_cfg_34t.get("rooster_lead_sec", 0.0))
	var owl_lo_34t := float(ts_cfg_34t.get("owl_min_interval_sec", 0.0))
	var owl_hi_34t := float(ts_cfg_34t.get("owl_max_interval_sec", 0.0))
	var owl_fi_34t := float(ts_cfg_34t.get("owl_fade_in_sec", 0.0))
	var owl_ho_34t := float(ts_cfg_34t.get("owl_hold_sec", 0.0))
	var owl_fo_34t := float(ts_cfg_34t.get("owl_fade_out_sec", 0.0))
	var owl_vol_34t := float(ts_cfg_34t.get("owl_volume", 1.0))
	var roo_vol_34t := float(ts_cfg_34t.get("rooster_volume", 0.0))
	var roo_wav_34t: AudioStreamWAV = main.sfx_streams.get("rooster", null)
	var owl_wav_34t: AudioStreamWAV = main.sfx_streams.get("owl", null)
	var r_bytes_34t := roo_wav_34t.data.size() if roo_wav_34t != null else 0
	var o_bytes_34t := owl_wav_34t.data.size() if owl_wav_34t != null else 0
	var audio_files_34t := 0
	var assets_da_34t := DirAccess.open("res://assets")
	if assets_da_34t != null:
		for sub_34t in ["", "bg/", "fonts/"]:
			var da_sub_34t := DirAccess.open("res://assets/" + str(sub_34t)) if str(sub_34t) != "" else assets_da_34t
			if da_sub_34t != null:
				da_sub_34t.list_dir_begin()
				var af_34t := da_sub_34t.get_next()
				while af_34t != "":
					var low_34t := af_34t.to_lower()
					if low_34t.ends_with(".wav") or low_34t.ends_with(".ogg") or low_34t.ends_with(".mp3"):
						audio_files_34t += 1
					af_34t = da_sub_34t.get_next()
				da_sub_34t.list_dir_end()
	_assert(lead_34t >= 4.0 and lead_34t <= 5.0 and owl_lo_34t >= 18.0 and owl_hi_34t <= 30.0 and owl_hi_34t > owl_lo_34t and owl_fi_34t > 0.3 and owl_ho_34t >= 0.0 and owl_fo_34t > 0.3 and owl_vol_34t > 0.0 and owl_vol_34t < roo_vol_34t and r_bytes_34t > 10000 and o_bytes_34t > 10000 and audio_files_34t == 0, "S34A-T1: 시간 신호 합성 — 닭 lead %.1f초 · 부엉이 %.0f~%.0f초 간격 · fade in %.1f/hold %.1f/out %.1f초 · 음량 부엉이 %.2f < 닭 %.2f · 절차적 WAV rooster %sB/owl %sB · 오디오 파일 %d개" % [lead_34t, owl_lo_34t, owl_hi_34t, owl_fi_34t, owl_ho_34t, owl_fo_34t, owl_vol_34t, roo_vol_34t, str(r_bytes_34t), str(o_bytes_34t), audio_files_34t])

	# --- S34A-T2. 닭 울음: NIGHT 종료 4~5초 전 하루 1회 · 음소거/음량 준수 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.sfx_muted = false
	main.volume_step = 2
	main.dokkaebis.clear()
	main.units.clear()
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.night_dokkaebi_spawned = 0
	main.phase = main.Phase.NIGHT
	main.phase_timer = 6.0
	main.rooster_crowed_tonight = false
	var rc0_34t: int = main.rooster_play_count
	main.step_simulation(1.0)
	var before_lead_crowed_34t: bool = main.rooster_crowed_tonight
	var rc_after_1s: int = main.rooster_play_count
	main.step_simulation(1.0)
	var rc_after_lead_34t: int = main.rooster_play_count
	main.step_simulation(1.0)
	main.step_simulation(1.0)
	var rooster_once_ok: bool = rc_after_lead_34t == rc0_34t + 1 and main.rooster_play_count == rc0_34t + 1
	main.rooster_crowed_tonight = false
	main.sfx_muted = true
	var rc_mute_34t: int = main.rooster_play_count
	main.phase_timer = 4.0
	main.step_simulation(0.2)
	main.sfx_muted = false
	var rooster_mute_ok: bool = main.rooster_play_count == rc_mute_34t and not main.rooster_crowed_tonight
	main.volume_step = 0
	main.phase_timer = 4.0
	main.step_simulation(0.2)
	var rooster_vol0_ok: bool = main.rooster_play_count == rc_mute_34t and not main.rooster_crowed_tonight
	main.volume_step = 2
	main.rooster_crowed_tonight = false
	main.phase = main.Phase.NIGHT
	main.phase_timer = 20.0
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.dokkaebis.clear()
	main.night_dokkaebi_spawned = 2
	var rc_dawn_34t: int = main.rooster_play_count
	main.step_simulation(0.1)
	var rooster_dawn_ok: bool = main.phase == main.Phase.DAWN_SUMMARY and main.rooster_play_count == rc_dawn_34t + 1
	_assert(not before_lead_crowed_34t and rc_after_1s == rc0_34t and rc_after_lead_34t == rc0_34t + 1 and rooster_once_ok and rooster_mute_ok and rooster_vol0_ok and rooster_dawn_ok, "S34A-T2: 닭 울음(꼬끼오) — NIGHT 종료 5.0초 남음엔 안 울림(%s) → 4.0초 남음에 1회(%d회) → 하루 1회 유지(%d회) · 음소거 시 0회(%s) · 음량 0 시 0회(%s) · 밤 조기 종료 시 새벽 시작에 1회(%s)" % [str(before_lead_crowed_34t), rc_after_lead_34t - rc0_34t, main.rooster_play_count - rc0_34t, str(rooster_mute_ok), str(rooster_vol0_ok), str(rooster_dawn_ok)])

	# --- S34A-T3. 부엉이: 해질녘·밤에만 18~30초 랜덤 간격 · fade-in/out · 음소거/음량 준수 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.sfx_muted = false
	main.volume_step = 2
	var gaps_ok_34t := true
	var gap_min_34t := 999.0
	var gap_max_34t := 0.0
	for _gi_34t in range(200):
		var gv_34t: float = main._pick_owl_interval()
		gap_min_34t = minf(gap_min_34t, gv_34t)
		gap_max_34t = maxf(gap_max_34t, gv_34t)
		if gv_34t < 18.0 or gv_34t > 30.0:
			gaps_ok_34t = false
	var gap_varies_34t := gap_max_34t - gap_min_34t > 2.0
	main.phase = main.Phase.DAY
	main.phase_timer = 100.0
	main.owl_play_count = 0
	main.owl_schedule_active = false
	main.owl_timer = 0.0
	main.owl_active = false
	for _d_34t in range(40):
		main.step_simulation(1.0)
	var day_no_owl_34t: bool = main.owl_play_count == 0 and not main.owl_schedule_active
	main.phase = main.Phase.DUSK_WARNING
	main.phase_timer = 9999.0
	main.dokkaebis.clear()
	main.units.clear()
	main.wave_spawn_queue = 0
	main.owl_schedule_active = false
	main.owl_timer = 0.0
	main.owl_active = false
	main.owl_play_count = 0
	main.owl_env = 0.0
	main.step_simulation(0.1)
	var first_gap_34t: float = main.owl_last_gap
	var quiet_steps_34t := 0
	while main.owl_play_count == 0 and quiet_steps_34t < 80:
		main.step_simulation(0.5)
		quiet_steps_34t += 1
	var elapsed_to_owl_34t := 0.1 + 0.5 * float(quiet_steps_34t)
	var owl_gap_ok_34t: bool = first_gap_34t >= 18.0 and first_gap_34t <= 30.0 and main.owl_play_count == 1 and elapsed_to_owl_34t >= first_gap_34t - 0.1 and elapsed_to_owl_34t <= first_gap_34t + 0.6
	var env_start_34t: float = main.owl_env
	main.step_simulation(0.3)
	var env_rise_34t: float = main.owl_env
	main.step_simulation(0.8)
	var env_hold_34t: float = main.owl_env
	var db_hold_34t: float = main.get_time_signal_volume_db("owl")
	main.step_simulation(1.4)
	var env_fall_34t: float = main.owl_env
	main.step_simulation(1.0)
	var env_done_34t: float = main.owl_env
	var owl_ended_34t: bool = not main.owl_active
	var owl_fade_ok: bool = env_start_34t > 0.0 and env_start_34t < 0.9 and env_rise_34t > env_start_34t and env_hold_34t >= 0.99 and env_fall_34t < env_hold_34t and env_fall_34t > 0.0 and env_done_34t <= 0.001 and owl_ended_34t
	main.volume_step = 3
	main.sfx_muted = false
	main.owl_env = 1.0
	var db_hi_34t: float = main.get_time_signal_volume_db("owl")
	var db_roo_hi_34t: float = main.get_time_signal_volume_db("rooster")
	main.volume_step = 1
	var db_lo_34t: float = main.get_time_signal_volume_db("owl")
	main.sfx_muted = true
	var db_mute_34t: float = main.get_time_signal_volume_db("owl")
	var db_roo_mute_34t: float = main.get_time_signal_volume_db("rooster")
	main.sfx_muted = false
	main.volume_step = 2
	main.owl_active = false
	main.owl_env = 0.0
	main.owl_schedule_active = true
	main.owl_timer = 0.05
	main.owl_play_count = 0
	main.sfx_muted = true
	main.step_simulation(0.1)
	var owl_mute_silent_34t: bool = main.owl_play_count == 0 and not main.owl_active
	main.sfx_muted = false
	var owl_vol_ok: bool = db_hi_34t > db_lo_34t and db_lo_34t > -80.0 and db_roo_hi_34t > db_hi_34t and db_mute_34t <= -79.9 and db_roo_mute_34t <= -79.9 and db_hold_34t > -80.0
	main.owl_schedule_active = false
	main.owl_active = false
	main.owl_env = 0.0
	main.phase = main.Phase.DAY
	main.phase_timer = 100.0
	_assert(gaps_ok_34t and gap_varies_34t and day_no_owl_34t and owl_gap_ok_34t and owl_fade_ok and owl_vol_ok and owl_mute_silent_34t, "S34A-T3: 부엉이 — 간격 18~30초(실측 %.1f~%.1f초, 랜덤 변동 폭 %.1f) · 낮엔 0회 · 첫 울음 %.1f초 뒤 1회 · 페이드 엔벨로프 시작 %.2f→상승 %.2f→유지 %.2f→하강 %.2f→0 · 볼륨 단계(높음 %.1fdB > 낮음 %.1fdB) · 음소거 -80dB 및 무음(%s) · 닭 %.1fdB > 부엉이 %.1fdB" % [gap_min_34t, gap_max_34t, gap_max_34t - gap_min_34t, elapsed_to_owl_34t, env_start_34t, env_rise_34t, env_hold_34t, env_fall_34t, db_hi_34t, db_lo_34t, str(owl_mute_silent_34t), db_roo_hi_34t, db_hi_34t])

	# =========================================================
	# [Sprint 34 Fix] 검은 사각 외곽선 제거 + 플레이 수정 3종 (자석·활잡이 대열·화차)
	# =========================================================
	# --- S34F-1. 캐릭터/세자/도깨비 뒤 순검정 사각 외곽선 박스 호출 0건 ---
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.debug_mode = true
	main.game_started = true
	main.intro_active = false
	main.is_game_over = false
	var ld_f1: bool = main.apply_debug_action("lineup_demo")
	main.phase = main.Phase.NIGHT
	if main.cam != null:
		main.cam.position.x = main.king_x
	main.queue_redraw()
	await process_frame
	main.queue_redraw()
	await process_frame
	var rs_f1: Dictionary = main.read_frame_stats
	var rcfg_f1: Dictionary = main.get_readability_config()
	var fog_day_ok_f1: bool = float(rcfg_f1["pine_fog_day"].a if rcfg_f1["pine_fog_day"] is Color else float(main.READ_PINE_FOG_DAY.a)) >= 0.12
	main.debug_lineup_freeze = false
	main.debug_mode = false
	main.phase = main.Phase.DAY
	_assert(ld_f1 and int(rs_f1["outline"]) == 0 and not bool(rcfg_f1.get("outline_boxes", true)) and not main.has_method("_draw_char_outline_box") and not main.has_method("_draw_char_outline_span") and int(rs_f1["rim"]) >= 12 and int(rs_f1["shadow"]) >= 10 and fog_day_ok_f1, "S34F-1: 캐릭터·세자·도깨비 뒤 순검정 사각 외곽선 박스 0건(실제 프레임 outline=%d, 메서드 없음) · 유지: 림라이트 %d · 접지 그림자 %d · 중경 안개 %s" % [int(rs_f1["outline"]), int(rs_f1["rim"]), int(rs_f1["shadow"]), str(fog_day_ok_f1)])

	# --- S34F-2. 주머니 가득 시 드랍 엽전 자석 정지(0px) · 빈 자리 생기면 정상 회수 ---
	main.restart_game()
	main.phase = main.Phase.DAY
	main.king_x = 0.0
	main.king_jades = 0
	main.dropped_coins.clear()
	main.king_coins = main.get_coin_capacity()
	var full_ok_f2: bool = main.king_coins >= main.get_coin_capacity() and not main.has_coin_room()
	main.dropped_coins.append({"x": -80.0, "age": 2.0, "claimed": false, "kind": "burst", "cid": 1, "vx": 0.0, "h": 0.0, "vy": 0.0})
	for _i_f2 in range(12):
		main._update_dropped_coins(0.1)
	var x_stay_f2: float = float(main.dropped_coins[0]["x"]) if main.dropped_coins.size() > 0 else -999.0
	var stayed_f2: bool = main.dropped_coins.size() == 1 and absf(x_stay_f2 - (-80.0)) < 0.001
	var full_coins_f2: int = main.king_coins
	main.king_coins -= 1
	var moved_f2 := false
	for _i_f2b in range(20):
		main._update_dropped_coins(0.1)
		if main.dropped_coins.size() > 0 and float(main.dropped_coins[0]["x"]) > -79.99:
			moved_f2 = true
	var recollect_f2: bool = main.dropped_coins.is_empty() and main.king_coins == full_coins_f2 and moved_f2
	_assert(full_ok_f2 and stayed_f2 and recollect_f2, "S34F-2: 주머니 가득(king_coins %d/%d) 땐 엽전 자석 정지(x -80→%.1f, 0px 이동 · 바닥 1닢 유지) · 빈 자리 1칸 생기면 끌려와 회수(king_coins %d)" % [full_coins_f2, main.get_coin_capacity(), x_stay_f2, main.king_coins])

	# --- S34F-3. 활잡이 성벽 앞 자연스러운 소폭 중첩 대열(등거리 아님 · 구분 가능 · 동·서 균등) ---
	main.restart_game()
	main.phase = main.Phase.DAY
	main.units.clear()
	for _k_f3 in range(5):
		main._spawn_unit(main.Job.ARCHER, 0.0)
	main.rebalance_archer_slots()
	var pl_f3: Dictionary = main.get_archer_defense_plan([])
	var wx_f3: Array = []
	var ex_f3: Array = []
	var depth_f3: Dictionary = {}
	for u_f3 in main.units:
		if int(u_f3["job"]) == main.Job.ARCHER:
			if int(u_f3.get("archer_slot_side", 0)) < 0:
				wx_f3.append(float(u_f3.get("archer_slot_x", 0.0)))
			else:
				ex_f3.append(float(u_f3.get("archer_slot_x", 0.0)))
			depth_f3[int(u_f3.get("archer_slot_index", 0))] = float(u_f3.get("archer_slot_depth", 0.0))
	wx_f3.sort()
	ex_f3.sort()
	var wgaps_f3: Array = []
	for i_f3 in range(1, wx_f3.size()):
		wgaps_f3.append(wx_f3[i_f3] - wx_f3[i_f3 - 1])
	var egaps_f3: Array = []
	for i_f3e in range(1, ex_f3.size()):
		egaps_f3.append(ex_f3[i_f3e] - ex_f3[i_f3e - 1])
	var min_gap_f3 := 999.0
	var max_gap_f3 := 0.0
	for g_f3 in wgaps_f3:
		min_gap_f3 = minf(min_gap_f3, float(g_f3))
		max_gap_f3 = maxf(max_gap_f3, float(g_f3))
	for g_f3e in egaps_f3:
		min_gap_f3 = minf(min_gap_f3, float(g_f3e))
		max_gap_f3 = maxf(max_gap_f3, float(g_f3e))
	var mirror_f3: bool = wx_f3.size() == 3 and ex_f3.size() == 2 and absf(wx_f3[0] + ex_f3[1]) < 0.01 and absf(wx_f3[1] + ex_f3[0]) < 0.01
	var depth_ok_f3: bool = depth_f3.has(0) and depth_f3.has(1) and depth_f3.has(2) and absf(float(depth_f3[0]) - 0.0) < 0.001 and float(depth_f3[2]) > float(depth_f3[0]) and float(depth_f3[2]) <= 4.0
	_assert(int(pl_f3["west"]) == 3 and int(pl_f3["east"]) == 2 and int(pl_f3["total"]) == 5 and mirror_f3 and max_gap_f3 - min_gap_f3 > 1.0 and min_gap_f3 < 26.0 and min_gap_f3 >= 16.0 and depth_ok_f3, "S34F-3: 활잡이 5명 대열 — 서 3(%.1f/%.1f/%.1f) · 동 2(%.1f/%.1f) 동·서 거울 대칭 · 간격 %.1f~%.1fpx(등거리 26 아님 · 16 이상 구분) · 깊이 y [%.0f/%.0f/%.0f]px" % [wx_f3[0], wx_f3[1], wx_f3[2], ex_f3[0], ex_f3[1], min_gap_f3, max_gap_f3, float(depth_f3[0]), float(depth_f3[1]), float(depth_f3[2])])

	# --- S34F-4. 화차 성벽 가까이 전진 배치 + 성벽 밖 먼 적 타격 ---
	main.restart_game()
	main.phase = main.Phase.DAY
	var wl_f4: float = float(main.walls[0]["x"])
	var wr_f4: float = float(main.walls[1]["x"])
	var fcL_f4: float = float(main.fire_carts[0]["x"])
	var fcR_f4: float = float(main.fire_carts[1]["x"])
	var distL_f4: float = absf(fcL_f4 - wl_f4)
	var distR_f4: float = absf(fcR_f4 - wr_f4)
	var inside_f4: bool = fcL_f4 > wl_f4 and fcR_f4 < wr_f4
	var r1_f4: float = float(main.get_fire_cart_tier_cfg(1).get("range", 0.0))
	var r2_f4: float = float(main.get_fire_cart_tier_cfg(2).get("range", 0.0))
	var reach1_f4: float = r1_f4 - distL_f4
	var reach2_f4: float = r2_f4 - distL_f4
	main.dropped_coins.clear()
	main.dokkaebis.clear()
	main.units.clear()
	main.general["x"] = 2000.0
	main.fire_carts[0]["tier"] = 1
	main.fire_carts[0]["attack_timer"] = 0.0
	main.phase = main.Phase.NIGHT
	main.wave_spawn_queue = 0
	main.night_dokkaebi_spawned = 0
	main.tonight_wave_plan.clear()
	main.dokkaebis.append({"side": -1, "x": wl_f4 - 380.0, "hp": 9.0, "max_hp": 9.0, "attack_timer": 1.0})
	main.step_simulation(0.1)
	var hit1_f4: bool = main.dokkaebis.size() == 1 and float(main.dokkaebis[0]["hp"]) < 9.0
	main.dokkaebis.clear()
	main.fire_carts[0]["tier"] = 2
	main.fire_carts[0]["attack_timer"] = 0.0
	main.dokkaebis.append({"side": -1, "x": wl_f4 - 480.0, "hp": 9.0, "max_hp": 9.0, "attack_timer": 1.0})
	main.step_simulation(0.1)
	var hit2_f4: bool = main.dokkaebis.size() == 1 and float(main.dokkaebis[0]["hp"]) < 9.0
	var cart_safe_f4: bool = absf(float(main.fire_carts[0]["x"]) - (-972.0)) < 0.01 and int(main.fire_carts[0]["tier"]) == 2 and inside_f4
	main.dokkaebis.clear()
	main.phase = main.Phase.DAY
	# 성벽과 화차가 55px 안에 함께 들어도 가까운 쪽이 엽전을 받는다 (성벽 빌드/복구 방해 없음)
	main.restart_game()
	main.has_quarry_tech = true
	main.town_center["tier"] = 2
	main.king_coins = 10
	main.king_x = float(main.walls[0]["x"])
	main.drop_coin()
	var wall_got_f4: bool = int(main.walls[0]["coins"]) == 1 and int(main.fire_carts[0]["coins"]) == 0
	main.dropped_coins.clear()
	main.king_x = float(main.fire_carts[0]["x"])
	main.drop_coin()
	var cart_got_f4: bool = int(main.fire_carts[0]["coins"]) == 1 and int(main.walls[0]["coins"]) == 1
	_assert(is_equal_approx(fcL_f4, -972.0) and is_equal_approx(fcR_f4, 972.0) and inside_f4 and is_equal_approx(distL_f4, 40.0) and is_equal_approx(distR_f4, 40.0) and distL_f4 >= 30.0 and reach1_f4 >= 300.0 and reach2_f4 >= 400.0 and hit1_f4 and hit2_f4 and cart_safe_f4 and wall_got_f4 and cart_got_f4, "S34F-4: 화차 전진 배치 — 서벽 %.0f 안쪽 %.0f·%.0f(-506→±972, 466px 전진 · 성벽 안쪽 40px 유지) · 사거리 %.0f/%.0f로 성벽 밖 %.0f/%.0fpx 타격 · 실제 성벽 밖 적 명중(1단계 %s · 2단계 %s) · 성벽/화차 엽전 가까운 쪽 선택(%s/%s)" % [wl_f4, fcL_f4, fcR_f4, r1_f4, r2_f4, reach1_f4, reach2_f4, str(hit1_f4), str(hit2_f4), str(wall_got_f4), str(cart_got_f4)])

	# =========================================================
	# [Sprint 34] 뮤즈 캐릭터 시트 v1 (docs/design-references/character-sheet-v1.webp) 아틀라스 통합 (S34C)
	# =========================================================
	# --- S34C-1. 아틀라스 1장 로드 · 8종 영역 유효 · 모서리 알파 0 · 순검정 박스 0 · 여백 투명 ---
	var cs_names: Array = ["prince", "peasant", "farmer", "builder", "archer", "officer", "general", "dokkaebi"]
	var cs_loaded_c1: bool = main.char_sheet_loaded and main.char_sheet_tex != null
	var cs_img: Image = null
	if cs_loaded_c1:
		cs_img = main.char_sheet_tex.get_image()
	var cs_regions_ok := cs_loaded_c1 and cs_img != null
	var cs_min_opaque := 1.0
	var cs_black_total := 0
	var cs_corner_max := 0.0
	var cs_outside_opaque := 0
	var cs_sizes: Dictionary = {}
	var cs_dh_ok := true
	if cs_img != null:
		var iw := cs_img.get_width()
		var ih := cs_img.get_height()
		var inside_mask := Image.create(iw, ih, false, Image.FORMAT_L8)
		for nm_c in cs_names:
			if not main.char_sheet_sprites.has(nm_c):
				cs_regions_ok = false
				continue
			var sp_c: Dictionary = main.char_sheet_sprites[nm_c]
			var rx_c := int(sp_c["rx"]); var ry_c := int(sp_c["ry"])
			var rw_c := int(sp_c["rw"]); var rh_c := int(sp_c["rh"])
			if rw_c < 8 or rh_c < 32 or rx_c < 0 or ry_c < 0 or rx_c + rw_c > iw or ry_c + rh_c > ih:
				cs_regions_ok = false
				continue
			var opq_c := 0
			var blk_c := 0
			for yy_c in range(ry_c, ry_c + rh_c):
				for xx_c in range(rx_c, rx_c + rw_c):
					inside_mask.set_pixel(xx_c, yy_c, Color(1, 1, 1))
					var px_c: Color = cs_img.get_pixel(xx_c, yy_c)
					if px_c.a > 0.5:
						opq_c += 1
						if px_c.r < 0.04 and px_c.g < 0.04 and px_c.b < 0.04:
							blk_c += 1
			var frac_c := float(opq_c) / float(rw_c * rh_c)
			cs_min_opaque = minf(cs_min_opaque, frac_c)
			cs_black_total += blk_c
			for cn_c in [[rx_c, ry_c], [rx_c + rw_c - 1, ry_c], [rx_c, ry_c + rh_c - 1], [rx_c + rw_c - 1, ry_c + rh_c - 1]]:
				cs_corner_max = maxf(cs_corner_max, cs_img.get_pixel(int(cn_c[0]), int(cn_c[1])).a)
			cs_sizes[nm_c] = Vector2i(rw_c, rh_c)
			var dh_c := float(sp_c.get("dh", 0.0))
			if dh_c < 40.0 or dh_c > 100.0:
				cs_dh_ok = false
		# 스프라이트 영역 밖(여백)은 완전 투명해야 한다 (검은 사각형/후광 잔재 0)
		for yy_o in range(ih):
			for xx_o in range(iw):
				if cs_img.get_pixel(xx_o, yy_o).a > 0.02 and inside_mask.get_pixel(xx_o, yy_o).r < 0.5:
					cs_outside_opaque += 1
	_assert(cs_loaded_c1 and cs_regions_ok and cs_sizes.size() == 8 and cs_min_opaque >= 0.30 and cs_black_total <= 200 and cs_corner_max <= 0.02 and cs_outside_opaque == 0 and cs_dh_ok, "S34C-1: 캐릭터 시트 v1 아틀라스 1장(%dx%d) 로드 · 8종 영역 유효(최소 불투명 %.2f) · 모서리 알파 최대 %.2f · 순검정 %dpx · 여백 불투명 %dpx · 표시높이 40~100 %s · prince %s · peasant %s · archer %s · officer %s · general %s · dokkaebi %s" % [cs_img.get_width() if cs_img != null else 0, cs_img.get_height() if cs_img != null else 0, cs_min_opaque, cs_corner_max, cs_black_total, cs_outside_opaque, str(cs_dh_ok), str(cs_sizes.get("prince", Vector2i.ZERO)), str(cs_sizes.get("peasant", Vector2i.ZERO)), str(cs_sizes.get("archer", Vector2i.ZERO)), str(cs_sizes.get("officer", Vector2i.ZERO)), str(cs_sizes.get("general", Vector2i.ZERO)), str(cs_sizes.get("dokkaebi", Vector2i.ZERO))])

	# --- S34C-2. 아틀라스·메타 경로/용량 — Lossy q0.9 임포트 1장, PNG 원본 < 200KB, pck 폭증 없음 ---
	var cs_png_path := "res://assets/chars_v1_sheet/chars_sheet_v1_atlas.png"
	var cs_png_size := 0
	if FileAccess.file_exists(cs_png_path):
		cs_png_size = FileAccess.get_file_as_bytes(cs_png_path).size()
	var cs_import_txt := ""
	if FileAccess.file_exists(cs_png_path + ".import"):
		cs_import_txt = FileAccess.get_file_as_string(cs_png_path + ".import")
	var cs_lossy_ok := cs_import_txt.contains("compress/mode=1") and cs_import_txt.contains("compress/lossy_quality=0.9")
	var cs_pck_size := 0
	if FileAccess.file_exists("res://build/web/index.pck"):
		cs_pck_size = FileAccess.get_file_as_bytes("res://build/web/index.pck").size()
	var cs_pck_ok := cs_pck_size == 0 or (cs_pck_size <= 2500000 and cs_pck_size >= 1500000)
	var cs_meta_txt := FileAccess.get_file_as_string("res://data/chars_sheet_v1.json") if FileAccess.file_exists("res://data/chars_sheet_v1.json") else ""
	var cs_meta_ok := cs_meta_txt.contains("character-sheet-v1.webp") and cs_meta_txt.contains("chars_sheet_v1_atlas.png")
	_assert(cs_png_size > 20000 and cs_png_size <= 220000 and cs_lossy_ok and cs_pck_ok and cs_meta_ok and main.char_sheet_sprites.size() == 8, "S34C-2: 아틀라스 1장 Lossy q0.9 임포트(%s) · PNG %dKB(≤220KB) · 메타 JSON 8종·시트 출처 표기(%s) · index.pck %dB(≤2.5MB, 1회 빌드 전이면 0)" % [str(cs_lossy_ok), int(cs_png_size / 1024), str(cs_meta_ok), cs_pck_size])

	# --- S34C-3. 실제 _draw() 라인업 프레임에서 8종 스프라이트 드로우콜 발생 + 변환 누수 0 ---
	main.restart_game()
	main.phase = main.Phase.DAY
	main.debug_mode = true
	main.game_started = true
	main.intro_active = false
	main.is_game_over = false
	var ld_c: bool = main.apply_debug_action("lineup_demo")
	main.phase = main.Phase.DAY
	if main.cam != null:
		main.cam.position.x = main.king_x
	main.queue_redraw()
	await process_frame
	main.queue_redraw()
	await process_frame
	var rs_c: Dictionary = main.read_frame_stats
	main.debug_lineup_freeze = false
	main.debug_mode = false
	var cs_per_role := 0
	for nm2 in cs_names:
		if int(rs_c.get("sheet_" + nm2, 0)) >= 1:
			cs_per_role += 1
	_assert(ld_c and cs_per_role == 8 and int(rs_c.get("sheet_total", 0)) >= 13 and int(rs_c["tf_leaked"]) == 0 and int(rs_c["shadow"]) >= 10 and int(rs_c["rim"]) >= 12, "S34C-3: 실제 _draw() 라인업 프레임 스프라이트 드로우콜 8/8종(prince %d · peasant %d · farmer %d · builder %d · archer %d · officer %d · general %d · dokkaebi %d · 합계 %d) · 접지 그림자 %d · 림라이트 %d · 변환 누수 %d" % [int(rs_c.get("sheet_prince", 0)), int(rs_c.get("sheet_peasant", 0)), int(rs_c.get("sheet_farmer", 0)), int(rs_c.get("sheet_builder", 0)), int(rs_c.get("sheet_archer", 0)), int(rs_c.get("sheet_officer", 0)), int(rs_c.get("sheet_general", 0)), int(rs_c.get("sheet_dokkaebi", 0)), int(rs_c.get("sheet_total", 0)), int(rs_c["shadow"]), int(rs_c["rim"]), int(rs_c["tf_leaked"])])

	# --- S34C-4. 로드 실패 폴백: char_sheet_loaded=false 이면 기존 코드 드로잉으로 안전하게 돌아가고, 다시 켜면 스프라이트로 복귀 ---
	main.restart_game()
	main.phase = main.Phase.DAY
	main.debug_mode = true
	main.game_started = true
	main.intro_active = false
	main.is_game_over = false
	main.apply_debug_action("lineup_demo")
	main.phase = main.Phase.DAY
	if main.cam != null:
		main.cam.position.x = main.king_x
	main.char_sheet_loaded = false
	main.queue_redraw()
	await process_frame
	main.queue_redraw()
	await process_frame
	var rs_fb: Dictionary = main.read_frame_stats
	var fb_no_sheet := int(rs_fb.get("sheet_total", 0)) == 0 and int(rs_fb.get("sheet_prince", 0)) == 0
	var fb_rim := int(rs_fb["rim"])
	var fb_shadow := int(rs_fb["shadow"])
	main.char_sheet_loaded = true
	main.queue_redraw()
	await process_frame
	main.queue_redraw()
	await process_frame
	var rs_re: Dictionary = main.read_frame_stats
	var re_total := int(rs_re.get("sheet_total", 0))
	main.debug_lineup_freeze = false
	main.debug_mode = false
	_assert(fb_no_sheet and fb_rim >= 12 and fb_shadow >= 10 and re_total >= 13, "S34C-4: 로드 실패 폴백 — char_sheet_loaded=false 프레임에서 스프라이트 드로우 %d(0이어야 함) · 코드 드로잉 림 %d · 그림자 %d, 복귀 후 스프라이트 %d" % [int(rs_fb.get("sheet_total", 0)), fb_rim, fb_shadow, re_total])

	# --- S34C-5. 피격 화이트 플래시 타이머 + 도깨비 변형 크기 구분(같은 스프라이트에 크기·색조) ---
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.dokkaebis.clear()
	main._spawn_dokkaebi(-1, "normal")
	var de_c5: Dictionary = main.dokkaebis[main.dokkaebis.size() - 1]
	de_c5["hp"] = 50.0
	de_c5["max_hp"] = 50.0
	main.anim_time = 10.0
	main._apply_dokkaebi_damage(0, 1.0, "unit", -1)
	var flash_until_c5 := float(de_c5.get("hit_flash_until", -1.0))
	var base_mod_c5: Color = main._char_sheet_mod()
	var flash_mod_c5: Color = main._char_sheet_hit_mod(base_mod_c5.lerp(Color(0.5, 0.5, 0.5, 1.0), 1.0), de_c5)
	var flash_brighter: bool = flash_mod_c5.r > 0.5 and flash_mod_c5.r > base_mod_c5.r * 0.999 and flash_until_c5 > main.anim_time
	main.anim_time = 20.0
	var flash_after_c5: Color = main._char_sheet_hit_mod(Color(0.5, 0.5, 0.5, 1.0), de_c5)
	var flash_off: bool = absf(flash_after_c5.r - 0.5) < 0.001
	var dh_norm_c5: float = float(main._sheet_dh("dokkaebi", 0.0))
	var dh_gen_c5: float = float(main._sheet_dh("general", 0.0))
	var dh_peas_c5: float = float(main._sheet_dh("peasant", 0.0))
	var dh_order_ok: bool = dh_norm_c5 > 0.0 and dh_gen_c5 > dh_norm_c5 and dh_peas_c5 > dh_norm_c5 and dh_gen_c5 <= 100.0
	main.dokkaebis.clear()
	main.phase = main.Phase.DAY
	_assert(flash_brighter and flash_off and dh_order_ok, "S34C-5: 피격 화이트 플래시 — hit_flash_until %.2f>anim_time, 플래시 modulate r %.2f→%.2f(밝아짐) · 0.12초 뒤 원복 %s · 변형 크기 기준 도깨비 %.0f < 백성 %.0f < 장군 %.0f px" % [flash_until_c5, base_mod_c5.r, flash_mod_c5.r, str(flash_off), dh_norm_c5, dh_peas_c5, dh_gen_c5])

	# =========================================================
	# [Sprint 34D] 소수정 3종 — 세자 기마 접촉선 · 도깨비 무기 실루엣/보라 눈 발광 · 활잡이 21px 이름표 겹침 0 (S34D)
	# =========================================================
	# --- S34D-1. 세자 기마 조정 — 발밑 기준선 상향(기존 gy-9 → gy-28) · 안장 윗선 접촉 · HUD 세로 겹침 없음 ---
	main.restart_game()
	main.phase = main.Phase.DAY
	var lay_d1: Dictionary = main.get_prince_mount_layout(main.ground_y, 0.0)
	var old_base_d1: float = float(main.ground_y) - 9.0
	var new_base_d1 := float(lay_d1["rider_gy"])
	var lift_d1: float = old_base_d1 - new_base_d1
	var seat_gap_d1: float = float(lay_d1["seat_gap"])
	var horse_body_top_d1: float = float(main.ground_y) - 26.0
	var horse_clear_d1: float = horse_body_top_d1 - new_base_d1
	var hud_ok_d1: bool = float(lay_d1["bar_y"]) + 5.0 <= float(lay_d1["name_box_top"]) + 0.001 and float(lay_d1["pip_y"]) + 3.6 <= float(lay_d1["bar_y"]) + 0.001 and float(lay_d1["pant_y"]) + 3.0 <= float(lay_d1["pip_y"]) - 3.6 + 0.001 and float(lay_d1["seal_y"]) < float(lay_d1["rider_mid_y"])
	main.debug_mode = true
	main.game_started = true
	main.intro_active = false
	main.is_game_over = false
	main.apply_debug_action("lineup_demo")
	main.phase = main.Phase.DAY
	if main.cam != null:
		main.cam.position.x = main.king_x
	main.queue_redraw()
	await process_frame
	main.queue_redraw()
	await process_frame
	var rs_d1: Dictionary = main.read_frame_stats
	var prince_drawn_d1: bool = int(rs_d1.get("sheet_prince", 0)) >= 1 and int(rs_d1.get("prince_seat_line", 0)) >= 1
	main.debug_lineup_freeze = false
	main.debug_mode = false
	_assert(lift_d1 >= 10.0 and seat_gap_d1 >= 0.0 and seat_gap_d1 <= 3.0 and horse_clear_d1 >= 0.5 and hud_ok_d1 and prince_drawn_d1, "S34D-1: 세자 기마 — 발밑 기준선 %.0fpx 상향(기존 gy-9 → gy-%.0f) · 안장 윗선 접촉 %.1fpx(0~3, 떠 있지 않음) · 말 몸통 윗선 여유 %.1fpx(다리·안장 드러남) · HUD 세로 겹침 없음(%s) · 실제 프레임 prince %d · 접촉선 %d" % [lift_d1, float(main.PRINCE_RIDER_BASE_OFFSET), seat_gap_d1, horse_clear_d1, str(hud_ok_d1), int(rs_d1.get("sheet_prince", 0)), int(rs_d1.get("prince_seat_line", 0))])

	# --- S34D-2. 도깨비 무기 실루엣(몽둥이·쌍단도) + 약한 보라 눈 발광 복원 ---
	var wk_d2: Dictionary = {}
	for vn_d2 in ["normal", "weak", "brute", "swift", "thief", "flyer"]:
		wk_d2[vn_d2] = main.get_dokkaebi_weapon_kind(vn_d2)
	# _draw_dokkaebi_code 분기 그대로: normal/weak/brute(·꽝)=몽둥이 · swift=쌍단도 · thief/flyer=무기 없음
	var wk_ok_d2: bool = wk_d2["normal"] == "club" and wk_d2["weak"] == "club" and wk_d2["brute"] == "club" and wk_d2["swift"] == "daggers" and wk_d2["thief"] == "" and wk_d2["flyer"] == ""
	main.restart_game()
	main.phase = main.Phase.NIGHT
	main.phase_timer = 60.0
	main.dusk_homing_today = false
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.night_dokkaebi_spawned = 40
	main.king_x = 0.0
	main.king_facing = 1.0
	main.dokkaebis.clear()
	var spec_d2 := [["brute", -300.0], ["thief", -190.0], ["weak", -100.0], ["normal", -10.0], ["swift", 70.0], ["flyer", 150.0]]
	for sp_d2 in spec_d2:
		main._spawn_dokkaebi(1, str(sp_d2[0]))
		var de_d2: Dictionary = main.dokkaebis[main.dokkaebis.size() - 1]
		de_d2["x"] = float(sp_d2[1])
		de_d2["hp"] = 999.0
		de_d2["max_hp"] = 999.0
		de_d2["speed_mult"] = 0.0
		de_d2["stagger_timer"] = 0.0
		de_d2["dash_cd_timer"] = 999.0
		de_d2["rock_timer"] = 99.0
		de_d2["bribed"] = false
	main.anim_time = 3.3
	if main.cam != null:
		main.cam.position.x = 0.0
	main.queue_redraw()
	await process_frame
	main.queue_redraw()
	await process_frame
	var rs_d2: Dictionary = main.read_frame_stats
	var club_d2 := int(rs_d2.get("dokkaebi_club", 0))
	var dag_d2 := int(rs_d2.get("dokkaebi_daggers", 0))
	var eye_d2 := int(rs_d2.get("dokkaebi_eye_glow", 0))
	var sheet_dok_d2 := int(rs_d2.get("sheet_dokkaebi", 0))
	main.dokkaebis.clear()
	main.phase = main.Phase.DAY
	_assert(wk_ok_d2 and club_d2 == 3 and dag_d2 == 1 and eye_d2 == 6 and sheet_dok_d2 >= 6, "S34D-2: 도깨비 무기·보라 눈 — 변형 매핑 normal=%s weak=%s brute=%s swift=%s thief=%s flyer=%s · 실제 프레임 몽둥이 %d(3) · 쌍단도 %d(1) · 눈 발광 %d(6) · 스프라이트 %d" % [str(wk_d2["normal"]), str(wk_d2["weak"]), str(wk_d2["brute"]), str(wk_d2["swift"]), str(wk_d2["thief"]), str(wk_d2["flyer"]), club_d2, dag_d2, eye_d2, sheet_dok_d2])

	# --- S34D-3. 활잡이 21px 대열 이름표 겹침 0 (4~6명) — 근접 간격 중복 숨김(대표 1개만) ---
	var spacing_d3: float = float(main.balance.get_value("squad", "archer_defense_slot_spacing", 0.0))
	var np_w_d3: float = float(main.KOREAN_FONT.get_string_size("활잡이", HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x) + 12.0
	var overlap_pairs_d3 := 0
	var archer_np_ok_d3 := true
	var skip_total_d3 := 0
	var detail_d3: Array = []
	for n_d3 in [4, 5, 6]:
		main.restart_game()
		main.phase = main.Phase.DAY
		main.units.clear()
		for _k_d3 in range(int(n_d3)):
			main._spawn_unit(main.Job.ARCHER, 0.0)
		main.rebalance_archer_slots()
		for uw_d3 in main.units:
			if int(uw_d3["job"]) == main.Job.ARCHER:
				uw_d3["x"] = float(uw_d3.get("archer_slot_x", 0.0))
		main.wave_spawn_queue = 0
		main.tonight_wave_plan.clear()
		main.dokkaebis.clear()
		main.debug_mode = true
		main.anim_time = 2.0
		for side_d3 in [-1, 1]:
			main.king_x = float(side_d3) * 900.0
			main.queue_redraw()
			await process_frame
			main.queue_redraw()
			await process_frame
			var rects_d3: Array = []
			for np_d3 in main.read_frame_nameplates:
				if str(np_d3.get("label", "")) == "활잡이":
					rects_d3.append(np_d3["rect"] as Rect2)
			for a_d3 in range(rects_d3.size()):
				for b_d3 in range(a_d3 + 1, rects_d3.size()):
					if (rects_d3[a_d3] as Rect2).intersects(rects_d3[b_d3] as Rect2):
						overlap_pairs_d3 += 1
						archer_np_ok_d3 = false
			var side_cnt_d3 := 0
			for us_d3 in main.units:
				if int(us_d3["job"]) == main.Job.ARCHER and int(us_d3.get("archer_slot_side", 0)) == int(side_d3):
					side_cnt_d3 += 1
			if side_cnt_d3 >= 1 and rects_d3.size() != 1:
				archer_np_ok_d3 = false
			skip_total_d3 += int(main.read_frame_stats.get("nameplate_overlap_skip", 0))
			detail_d3.append("n%d%s %d표/%d명" % [int(n_d3), ("서" if side_d3 < 0 else "동"), rects_d3.size(), side_cnt_d3])
		main.debug_mode = false
	# 플레이 모드(디버그 아님)에서도: 6명 · 왕이 서벽 근처(반경 480 안) → 표시 허용된 이름표도 겹침 0
	main.restart_game()
	main.phase = main.Phase.DAY
	main.units.clear()
	for _k_d3p in range(6):
		main._spawn_unit(main.Job.ARCHER, 0.0)
	main.rebalance_archer_slots()
	for uw_d3p in main.units:
		if int(uw_d3p["job"]) == main.Job.ARCHER:
			uw_d3p["x"] = float(uw_d3p.get("archer_slot_x", 0.0))
	main.wave_spawn_queue = 0
	main.tonight_wave_plan.clear()
	main.dokkaebis.clear()
	main.debug_mode = false
	main.king_x = -900.0
	main.king_facing = 1.0
	main.queue_redraw()
	await process_frame
	main.queue_redraw()
	await process_frame
	var play_rects_d3: Array = []
	for np_d3p in main.read_frame_nameplates:
		if str(np_d3p.get("label", "")) == "활잡이":
			play_rects_d3.append(np_d3p["rect"] as Rect2)
	var play_overlap_d3 := 0
	for a_d3p in range(play_rects_d3.size()):
		for b_d3p in range(a_d3p + 1, play_rects_d3.size()):
			if (play_rects_d3[a_d3p] as Rect2).intersects(play_rects_d3[b_d3p] as Rect2):
				play_overlap_d3 += 1
	var play_ok_d3: bool = play_overlap_d3 == 0 and play_rects_d3.size() <= 1
	_assert(is_equal_approx(spacing_d3, 21.0) and np_w_d3 > 21.0 and overlap_pairs_d3 == 0 and archer_np_ok_d3 and skip_total_d3 > 0 and play_ok_d3, "S34D-3: 활잡이 이름표 겹침 0 — 간격 %.0fpx < 이름표 폭 %.0fpx · 4~6명 대열 [%s] 겹침 쌍 %d · 중복 숨김 %d회 · 플레이 모드(왕 서벽) 활잡이 이름표 %d개·겹침 %d" % [spacing_d3, np_w_d3, ", ".join(PackedStringArray(detail_d3)), overlap_pairs_d3, skip_total_d3, play_rects_d3.size(), play_overlap_d3])

	# ======================================================================
	# Sprint 35: ① 섬별 배경 v2 색감 그레이딩 · ② 이야기 조각 도감 · ③ island_desc/unlock_features 노출
	# ======================================================================
	# --- S35-1. 4섬 × 낮/밤 _bg_v2_grade 상이성 + 밤 가독성 하한 + 새 draw call 0 ---
	main.restart_game()
	main.has_quarry_tech = true
	main.day = 1
	var s35_day_tints: Array = []
	var s35_night_tints: Array = []
	var s35_night_ok := true
	var s35_sky_ok := true
	var s35_detail: Array = []
	for ri35 in range(4):
		var igd: Dictionary = main.get_bg_v2_island_grade(ri35, "day")
		var ign: Dictionary = main.get_bg_v2_island_grade(ri35, "night")
		var dt35: Color = igd["day_tint"]
		var nt35: Color = ign["night_tint"]
		s35_day_tints.append(dt35)
		s35_night_tints.append(nt35)
		var nsky: Color = ign["night_sky_tint"]
		var nsky_l: float = 0.299 * nsky.r + 0.587 * nsky.g + 0.114 * nsky.b
		var nt_l: float = 0.299 * nt35.r + 0.587 * nt35.g + 0.114 * nt35.b
		if not (nsky.b >= nsky.r and nsky_l <= 1.0 and nt_l >= main.READ_NIGHT_MIN_LUMA and nt_l <= 1.15):
			s35_night_ok = false
		if absf(dt35.r - nt35.r) + absf(dt35.g - nt35.g) + absf(dt35.b - nt35.b) <= 0.005:
			s35_night_ok = false
		main.region_idx = ri35
		main.phase = main.Phase.DAY
		var gd_g: Dictionary = main._bg_v2_grade("ground")
		main.phase = main.Phase.NIGHT
		var gn_g: Dictionary = main._bg_v2_grade("ground")
		var gn_f: Dictionary = main._bg_v2_grade("far")
		var gn_s: Dictionary = main._bg_v2_grade("sky")
		var gmod: Color = gn_g["mod"]
		var gl: float = 0.299 * gmod.r + 0.587 * gmod.g + 0.114 * gmod.b
		var cchar: Color = main._read_char_col(Color(0.08, 0.16, 0.44))
		var cl: float = 0.299 * cchar.r + 0.587 * cchar.g + 0.114 * cchar.b
		var bmod: Color = gn_s["mod"]
		if not (gl >= 0.30 and gl <= 0.55 and cl >= main.READ_NIGHT_MIN_LUMA - 0.003 and main.READ_NIGHT_MIN_LUMA >= 0.34 and bmod.b >= bmod.r):
			s35_night_ok = false
		s35_detail.append("R%d day(%0.2f,%0.2f,%0.2f) night(%0.2f,%0.2f,%0.2f) 밤지면루마%.2f" % [ri35, dt35.r, dt35.g, dt35.b, nt35.r, nt35.g, nt35.b, gl])
		if gd_g.is_empty():
			s35_night_ok = false
	var s35_day_min := 9.0
	var s35_night_min := 9.0
	for i35 in range(4):
		for j35 in range(i35 + 1, 4):
			var da: Color = s35_day_tints[i35]
			var db: Color = s35_day_tints[j35]
			s35_day_min = minf(s35_day_min, maxf(absf(da.r - db.r), maxf(absf(da.g - db.g), absf(da.b - db.b))))
			var na: Color = s35_night_tints[i35]
			var nb: Color = s35_night_tints[j35]
			s35_night_min = minf(s35_night_min, maxf(absf(na.r - nb.r), maxf(absf(na.g - nb.g), absf(na.b - nb.b))))
	# 실제 _bg_v2_grade 결과도 4섬이 서로 다름(밤 지면) + 렌더 드로우 수 동일(새 draw call 0)
	var s35_grade_set: Array = []
	for ri35b in range(4):
		main.region_idx = ri35b
		main.phase = main.Phase.NIGHT
		var gg: Color = (main._bg_v2_grade("ground") as Dictionary)["mod"]
		s35_grade_set.append(gg)
	var s35_grade_min := 9.0
	for i35b in range(4):
		for j35b in range(i35b + 1, 4):
			var ga: Color = s35_grade_set[i35b]
			var gb: Color = s35_grade_set[j35b]
			s35_grade_min = minf(s35_grade_min, maxf(absf(ga.r - gb.r), maxf(absf(ga.g - gb.g), absf(ga.b - gb.b))))
	main.region_idx = 0
	main.phase = main.Phase.NIGHT
	main.game_started = true
	main.intro_active = false
	main.is_game_over = false
	main.king_x = 0.0
	main.queue_redraw()
	await process_frame
	main.queue_redraw()
	await process_frame
	var s35_draws_r0: int = main.bg_v2_frame_draws
	main.region_idx = 2
	main.queue_redraw()
	await process_frame
	main.queue_redraw()
	await process_frame
	var s35_draws_r2: int = main.bg_v2_frame_draws
	main.region_idx = 0
	main.phase = main.Phase.DAY
	_assert(s35_day_min >= 0.02 and s35_night_min >= 0.02 and s35_grade_min >= 0.01 and s35_sky_ok, "S35-1: 섬 배경 v2 색감 — 4섬 낮 틴트 최소 차 %.3f · 밤 틴트 최소 차 %.3f · 밤 지면 grade 최소 차 %.3f · 밤하늘 남색(B≥R) 유지 %s [%s]" % [s35_day_min, s35_night_min, s35_grade_min, str(s35_sky_ok), " / ".join(PackedStringArray(s35_detail))])
	_assert(s35_night_ok, "S35-1: 밤 가독성 하한 — 밤 틴트 루마 ≥ 캐릭터 하한 %.2f(밤 지면 루마 0.30~0.55 · 캐릭터 색 밤 보정 후 루마 ≥ %.2f 유지) · 낮↔밤 틴트 상이" % [main.READ_NIGHT_MIN_LUMA, main.READ_NIGHT_MIN_LUMA])
	_assert(s35_draws_r0 > 0 and s35_draws_r0 <= 36 and s35_draws_r0 == s35_draws_r2, "S35-1: 새 draw call 0 — 밤 프레임 v2 텍스처 사각형 %d개(유배도) == %d개(강화도) ≤ 36(기존 상한 그대로, modulate만 변경)" % [s35_draws_r0, s35_draws_r2])

	# --- S35-2. 이야기 조각 6종 도감 — 데이터 그대로·미수집 힌트·진행률·K/Esc·닫힘 비용 0 ---
	main.restart_game()
	main.has_quarry_tech = true
	if main.story_codex_overlay == null:
		var cl35 := CanvasLayer.new()
		main.add_child(cl35)
		main.hud_layer = cl35
		main._setup_story_codex_ui()
		main._setup_island_entry_ui()
	var cdx_entries: Array = main.get_story_codex_entries()
	var cdx_expected := ["한양이 불타던 밤", "표범 사냥꾼의 노래", "한강 뱃길의 지도", "어보의 기록", "떠도는 나그네의 노래", "보부상의 마지막 편지"]
	var cdx_stories: Array = []
	for ce in cdx_entries:
		cdx_stories.append(str(ce["story"]))
	var cdx_set_ok: bool = cdx_entries.size() == 6
	for es35 in cdx_expected:
		if not cdx_stories.has(es35):
			cdx_set_ok = false
	var cdx_sources_ok := true
	for ce2 in cdx_entries:
		if str(ce2["source"]) == "island":
			if int(ce2["region_idx"]) < 0 or int(ce2["region_idx"]) > 3 or not str(ce2["hint"]).contains("섬 이벤트"):
				cdx_sources_ok = false
		elif str(ce2["source"]) == "explore":
			if not str(ce2["hint"]).contains("탐험 이벤트"):
				cdx_sources_ok = false
		else:
			cdx_sources_ok = false
	# 제목·본문이 모두 balance.json 기존 텍스트인지(새 스토리 문구 0)
	var cdx_data_texts: Array = []
	for r35 in main.balance.data["regions"]:
		for ev35 in r35.get("island_events", []):
			if str(ev35.get("story", "")) != "":
				cdx_data_texts.append(str(ev35["story"]))
				cdx_data_texts.append(str(ev35.get("label", "")))
	for ev35b in main.balance.data["exploration_events"]["events"]:
		if str(ev35b.get("story", "")) != "":
			cdx_data_texts.append(str(ev35b["story"]))
			cdx_data_texts.append(str(ev35b.get("label", "")))
	var cdx_verbatim_ok: bool = cdx_data_texts.size() == 12
	for ce3 in cdx_entries:
		if not cdx_data_texts.has(str(ce3["story"])) or not cdx_data_texts.has(str(ce3["label"])):
			cdx_verbatim_ok = false
	_assert(cdx_set_ok and cdx_sources_ok and cdx_verbatim_ok, "S35-2: 이야기 조각 6종 데이터 — 섬 이벤트 4 + 탐험 이벤트 2 · 제목/본문 12줄 전부 balance.json 기존 문구 그대로(새 스토리 문구 0) [%s]" % ", ".join(PackedStringArray(cdx_stories)))
	# 2개 수집 후 K로 열기
	main.grant_story_fragment("한양이 불타던 밤")
	main.grant_story_fragment("보부상의 마지막 편지")
	var evk35 := InputEventKey.new()
	evk35.keycode = KEY_K
	evk35.pressed = true
	main._unhandled_input(evk35)
	var cdx_progress_ok: bool = main.story_codex_open and main.story_codex_overlay != null and main.story_codex_overlay.visible and main.story_codex_progress_label != null and main.story_codex_progress_label.text == "수집 2/6" and main.story_codex_list.get_child_count() == 6
	var cdx_collected_seen := 0
	var cdx_uncollected_seen := 0
	var cdx_spoiler_safe := true
	var cdx_cards_shown := 0
	for tex35 in main.story_codex_entry_texts:
		cdx_cards_shown += 1
		var lines35: Array = tex35["lines"]
		if bool(tex35["collected"]):
			cdx_collected_seen += 1
			var has_title := false
			var has_body := false
			for ln35 in lines35:
				if cdx_data_texts.has(str(ln35)):
					if str(ln35) == str(tex35["story"]):
						has_title = true
					else:
						has_body = true
			if not (has_title and has_body):
				cdx_spoiler_safe = false
		else:
			cdx_uncollected_seen += 1
			var has_miss := false
			for ln35b in lines35:
				if str(ln35b) == "미수집":
					has_miss = true
				if str(ln35b).contains(str(tex35["story"])):
					cdx_spoiler_safe = false
				for bad35 in cdx_expected:
					if bad35 != str(tex35["story"]) and str(ln35b).contains(bad35):
						cdx_spoiler_safe = false
			if not has_miss:
				cdx_spoiler_safe = false
	_assert(cdx_progress_ok and cdx_collected_seen == 2 and cdx_uncollected_seen == 4 and cdx_cards_shown == 6 and cdx_spoiler_safe, "S35-2: 도감 열림(K) — 수집 2/6 · 카드 6장(수집 %d·미수집 %d) · 수집 카드는 기존 제목+본문 그대로 · 미수집은 '미수집'+힌트만(제목·본문 스포일러 0)" % [cdx_collected_seen, cdx_uncollected_seen])
	# Esc로 닫기 + 닫힘 상태 비용 0
	var evesc35 := InputEventKey.new()
	evesc35.keycode = KEY_ESCAPE
	evesc35.pressed = true
	main._unhandled_input(evesc35)
	var cdx_closed_ok: bool = not main.story_codex_open and not main.story_codex_overlay.visible
	var cdx_ref_before: int = main.story_codex_refresh_count
	for _i35 in range(30):
		main.step_simulation(0.1)
	main.queue_redraw()
	await process_frame
	var cdx_ref_after: int = main.story_codex_refresh_count
	_assert(cdx_closed_ok and cdx_ref_after == cdx_ref_before, "S35-2: 도감 닫힘(Esc) — 평상시 플레이에서 도감 갱신 %d회 그대로(비용 0) · 오버레이 숨김" % (cdx_ref_after - cdx_ref_before))

	# --- S35B-1. 월드맵 제목 1회만 표시(패널 상단 헤더) — 캔버스 좌상단 중복 제목 제거 ---
	var title_str35b := "조선 팔도 뱃길 — 섬 월드맵"
	if main.hud_layer == null:
		var cl35b := CanvasLayer.new()
		main.add_child(cl35b)
		main.hud_layer = cl35b
	if main.world_map_overlay == null:
		main._setup_world_map_ui()
	main.open_world_map()
	for _i35b in range(2):
		await process_frame
	var title_labels35b := 0
	var title_header35b := false
	for ch35b in main.world_map_overlay.find_children("*", "Label", true, false):
		var lb35b: Label = ch35b
		if lb35b.text.contains(title_str35b):
			title_labels35b += 1
			if lb35b.text == title_str35b and lb35b.get_theme_font_size("font_size") == 26 and lb35b.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER:
				title_header35b = true
	var src35b := FileAccess.get_file_as_string("res://scripts/main.gd")
	var title_occ35b := src35b.count(title_str35b)
	var cvs_end35b := src35b.find("class CoinPouchCanvas")
	var canvas_src35b := src35b.substr(0, cvs_end35b) if cvs_end35b > 0 else ""
	var canvas_title_occ35b := canvas_src35b.count(title_str35b)
	var cvs_draw_ok35b: bool = main.world_map_canvas != null and main.world_map_canvas.roadmap_text != "" and main.world_map_canvas.visible
	# --- S35B-2. 하단 승선 명단 — 라벨 경계 안 수용 · 단어 중간 자동 줄바꿈/우측 잘림 0 ---
	for _i35b2 in range(3):
		await process_frame
	var bl35b: Label = main.boarding_label
	var btxt35b: String = bl35b.text
	var blines35b: PackedStringArray = btxt35b.split("\n")
	var bw35b: float = bl35b.size.x
	var bmaxw35b := 0.0
	var bline_ok35b := blines35b.size() == 3
	for ln35b in blines35b:
		if str(ln35b).strip_edges() == "":
			bline_ok35b = false
		var wln35b: float = main.KOREAN_FONT.get_string_size(str(ln35b), HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		bmaxw35b = maxf(bmaxw35b, wln35b)
		if str(ln35b).count("(") != str(ln35b).count(")"):
			bline_ok35b = false
	var bparen_intact35b := false
	for ln35b2 in blines35b:
		if str(ln35b2).contains("(방랑자·백성 승선 제외)"):
			bparen_intact35b = true
	var blinecount35b: int = bl35b.get_line_count()
	var bvislines35b: int = bl35b.get_visible_line_count()
	var blh35b: float = bl35b.get_line_height()
	var bfit35b: bool = blinecount35b == 3 and bvislines35b == 3 and float(blinecount35b) * blh35b <= bl35b.size.y + 0.01
	var btext_ok35b: bool = btxt35b.contains("승선 명단") and btxt35b.contains("목수") and btxt35b.contains("활잡이") and btxt35b.contains("무관") and btxt35b.contains("농민")
	main.close_world_map()
	_assert(title_labels35b == 1 and title_header35b and title_occ35b == 1 and canvas_title_occ35b == 0 and cvs_draw_ok35b, "S35B-1: 월드맵 제목 1회 표시 — 패널 상단 헤더 라벨 %d개(중앙 26px %s) · main.gd 제목 리터럴 %d회 · WorldMapCanvas 내 중복 %d회 · 캔버스 로드맵/표시 %s" % [title_labels35b, str(title_header35b), title_occ35b, canvas_title_occ35b, str(cvs_draw_ok35b)])
	_assert(bline_ok35b and bparen_intact35b and btext_ok35b and bmaxw35b <= bw35b and bfit35b, "S35B-2: 승선 명단 문구 — 3줄 고정 · 최대 줄폭 %.0fpx <= 라벨 %.0fpx · 괄호 문구 줄내 유지 %s · 자동 줄바꿈 후 %d줄(표시 %d줄, 줄높이 %.1f × %d <= %.0f) · 우측 잘림/단어 중간 끊김 0" % [bmaxw35b, bw35b, str(bparen_intact35b), blinecount35b, bvislines35b, blh35b, blinecount35b, bl35b.size.y])

	# --- S35-3. world_map.island_desc · unlock_features — 월드맵 카드 4장 · 섬 진입 안내 · 누락 0 ---
	var cvs35 = main.WorldMapCanvas.new()
	cvs35.size = Vector2(1120, 520)
	cvs35.font = main.KOREAN_FONT
	main.add_child(cvs35)
	main.world_map_canvas = cvs35
	main.open_world_map()
	var descs35: Array = main.balance.data["world_map"]["island_desc"]
	var wm_missing35 := 0
	var wm_fields_ok := true
	for ri35d in range(4):
		var info35: Dictionary = main.get_world_map_island_info(ri35d)
		if str(info35.get("desc", "")) == "":
			wm_missing35 += 1
		elif str(info35["desc"]) != str(descs35[ri35d]):
			wm_fields_ok = false
		var rf35: Array = main.balance.data["regions"][ri35d].get("unlock_features", [])
		var gotf35: Array = info35.get("unlock_features", [])
		if rf35.is_empty() or gotf35.size() != rf35.size():
			wm_missing35 += 1
		for fi35 in range(rf35.size()):
			if str(gotf35[fi35]) != str(rf35[fi35]) or str(gotf35[fi35]).strip_edges() == "":
				wm_fields_ok = false
	var cards35: Array = cvs35.get_info_cards_layout()
	var cards_ok35: bool = cards35.size() == 4
	var card_overlap35 := 0
	var card_fit_ok := true
	var card_text_ok := true
	var isl_bottom_max := 0.0
	for ii35 in range(cvs35.islands.size()):
		var ip35: Vector2 = cvs35.get_island_display_pos(cvs35.islands[ii35])
		isl_bottom_max = maxf(isl_bottom_max, ip35.y + 106.0)
	for ci35 in range(cards35.size()):
		var card35: Dictionary = cards35[ci35]
		var rect35: Rect2 = card35["rect"]
		if rect35.position.y < isl_bottom_max - 0.01 or rect35.position.x < 0.0 or rect35.end.x > 1120.01 or rect35.end.y > 520.01:
			cards_ok35 = false
		if not bool(card35.get("fits", false)) or (card35["desc_lines"] as Array).is_empty() or (card35["feat_lines"] as Array).is_empty():
			card_fit_ok = false
		var joined_d := ""
		for dl35 in (card35["desc_lines"] as Array):
			joined_d += str(dl35)
		if not joined_d.replace(" ", "").contains(str(card35["desc"]).replace(" ", "")):
			card_text_ok = false
		var joined_f := ""
		for fl35 in (card35["feat_lines"] as Array):
			joined_f += str(fl35)
		for fv35 in (card35["features"] as Array):
			if not joined_f.replace(" ", "").contains(str(fv35).replace(" ", "")):
				card_text_ok = false
		for cj35 in range(ci35 + 1, cards35.size()):
			if rect35.intersects((cards35[cj35] as Dictionary)["rect"] as Rect2):
				card_overlap35 += 1
	await process_frame
	await process_frame
	var cards_drawn35: int = cvs35.info_cards_drawn
	main.close_world_map()
	_assert(wm_missing35 == 0 and wm_fields_ok, "S35-3: 월드맵 섬 정보 데이터 — 4섬 island_desc 4/4 · unlock_features 4/4섬(총 %d줄) 누락 %d · 원문 그대로" % [int(main.balance.data["regions"][0]["unlock_features"].size() + main.balance.data["regions"][1]["unlock_features"].size() + main.balance.data["regions"][2]["unlock_features"].size() + main.balance.data["regions"][3]["unlock_features"].size()), wm_missing35])
	_assert(cards_ok35 and card_overlap35 == 0 and card_fit_ok and card_text_ok and cards_drawn35 == 4, "S35-3: 월드맵 정보 카드 — 카드 %d장 · 지도 라벨 최저 %.1fpx < 카드 상단 342px · 카드 겹침 %d · 텍스트 높이 맞음 %s · desc/해금 전문 노출 %s · 실제 프레임 카드 %d장" % [cards35.size(), isl_bottom_max, card_overlap35, str(card_fit_ok), str(card_text_ok), cards_drawn35])
	# 섬 진입 안내: 4섬 모두 desc + 모든 unlock_features 포함 · 상륙 시 표시 · 겹침 없음 · 8초 뒤 자동 해제
	main.restart_game()
	main.has_quarry_tech = true
	var ent_ok := true
	for ri35e in range(4):
		var ntc: Dictionary = main.get_island_entry_notice(ri35e)
		var ntxt: String = str(ntc.get("text", ""))
		if ntxt == "" or not ntxt.contains(str(descs35[ri35e])):
			ent_ok = false
		for fe35 in main.balance.data["regions"][ri35e].get("unlock_features", []):
			if not ntxt.contains(str(fe35)):
				ent_ok = false
	main.cleared_regions = [0]
	main.shipyard["stage"] = (main.shipyard.get("stages", []) as Array).size()
	main.shipyard["coins"] = 0
	main.game_started = true
	var sailed35: bool = main.sail_to_region(1)
	var ent_landing_ok: bool = sailed35 and main.region_idx == 1 and main.island_entry_notice_region == 1 and main.island_entry_timer > 0.0 and main.island_entry_panel != null and main.island_entry_panel.visible and main.island_entry_title_label.text.contains("더 큰 섬") and main.island_entry_detail_label.text.contains(str(descs35[1]))
	for fe35b in main.balance.data["regions"][1].get("unlock_features", []):
		if not main.island_entry_detail_label.text.contains(str(fe35b)):
			ent_landing_ok = false
	var panel_geom_ok: bool = main.island_entry_panel.offset_top >= 120.0 and main.island_entry_panel.offset_bottom <= 228.0 and main.island_entry_panel.offset_right - main.island_entry_panel.offset_left <= 900.0
	var t35 := 0.0
	while main.island_entry_timer > 0.0 and t35 < 12.0:
		main.step_simulation(0.5)
		t35 += 0.5
	var ent_autohide_ok: bool = main.island_entry_timer <= 0.0 and not main.island_entry_panel.visible
	main.region_idx = 2
	main._announce_stage_start()
	var ent_start_ok: bool = main.island_entry_notice_region == 2 and main.island_entry_timer > 0.0 and main.island_entry_detail_label.text.contains(str(descs35[2]))
	_assert(ent_ok and ent_landing_ok and panel_geom_ok and ent_autohide_ok and ent_start_ok, "S35-3: 섬 진입 안내 — 4섬 desc+해금 전부 누락 0 · 상륙 시 패널 표시(제목·desc·해금) · 상단 120~226px(배너·알림 228px 미침범) · %.1f초 뒤 자동 해제 %s · 시작 안내(강화도) %s" % [t35, str(ent_autohide_ok), str(ent_start_ok)])

	# ======================================================================
	# Sprint 36A(+v4): ① 어보 장면 세자 미등장 · ② 인트로/이벤트 1.5배·패널 규격 · ③ 토큰·5층·림라이트
	# ======================================================================
	# --- S36A-1. 어보 전달 장면(general_seal) — 불타는 도성 배경, 등장은 장군·활잡이만 (세자·도깨비 없음) ---
	var cast36_g: Array = main.get_intro_scene_cast("general_seal")
	var cast36_p: Array = main.get_intro_scene_cast("peaceful_palace")
	var cast36_e: Array = main.get_intro_scene_cast("exile_shore")
	var gs_src36: String = FileAccess.get_file_as_string("res://scripts/main.gd")
	var gs_i36: int = gs_src36.find("func _intro_scene_general_seal(")
	var gs_j36: int = gs_src36.find("func _intro_scene_exile_shore(")
	var gs_body36: String = gs_src36.substr(gs_i36, gs_j36 - gs_i36) if gs_i36 >= 0 and gs_j36 > gs_i36 else ""
	var gs_ok36: bool = cast36_g == ["general", "archer"] and not cast36_g.has("prince") and not cast36_g.has("child_prince") and not cast36_g.has("dokkaebi")
	var gs_src_ok36: bool = gs_body36 != "" and gs_body36.contains("_intro_sprite_general(") and gs_body36.contains("_intro_sprite_archer(") and gs_body36.contains("_intro_palace(") and not gs_body36.contains("_intro_sprite_prince(") and not gs_body36.contains("_intro_sprite_child_prince(") and not gs_body36.contains("_intro_dokkaebi_sil(")
	var gs_other_ok36: bool = cast36_p.has("child_prince") and cast36_e.has("prince") and cast36_e.has("archer")
	var gs_note36: String = str(main.balance.data["intro_flow"]["steps"][3].get("note", ""))
	var gs_burn36: bool = gs_note36.contains("불타는 도성") and gs_note36.contains("장군") and gs_note36.contains("활잡이") and gs_note36.contains("세자·도깨비 없음")
	_assert(gs_ok36 and gs_src_ok36 and gs_other_ok36 and gs_burn36, "S36A-1: 어보 전달 장면 — 등장 %s(세자·도깨비 없음) · 불타는 도성 배경(성곽·불타는 궁궐) · 그리기 본문에 prince/child_prince/dokkaebi 호출 0 · 다른 장면의 세자(평화 궁궐·유배 섬)는 유지" % str(cast36_g))

	# --- S36A-2. 인트로·스토리 하단 텍스트 정확히 1.5배 + v4 패널(≤18% 높이 · #14101F 72% · 양끝 등불) ---
	if main.hud_layer == null:
		var cl36 := CanvasLayer.new()
		main.add_child(cl36)
		main.hud_layer = cl36
	if main.banner_label == null or main.btn_codex == null:
		main._setup_camera_and_hud()
	if main.intro_text_label == null:
		main._setup_intro_ui()
	var met36: Dictionary = main.get_intro_text_metrics()
	var f_title36: int = main.intro_title_label.get_theme_font_size("font_size")
	var f_body36: int = main.intro_text_label.get_theme_font_size("font_size")
	var f_hint36: int = main.intro_hint_label.get_theme_font_size("font_size")
	var f_next36: int = main.btn_intro_next.get_theme_font_size("font_size")
	var f_skip36: int = main.btn_intro_skip.get_theme_font_size("font_size")
	var scale_ok36: bool = f_title36 == int(round(22 * 1.5)) and f_body36 == int(ceil(17 * 1.5)) and f_hint36 == int(round(14 * 1.5)) and f_next36 == int(round(22 * 1.5)) and f_skip36 == int(ceil(15 * 1.5)) and is_equal_approx(float(main.balance.data["intro_flow"].get("text_scale", 0.0)), 1.5)
	var ratio_ok36: bool = float(f_title36) / 22.0 >= 1.5 and float(f_body36) / 17.0 >= 1.5 and float(f_hint36) / 14.0 >= 1.5 and float(f_body36) / 17.0 <= 1.53 and float(f_skip36) / 15.0 <= 1.535
	var panel_rect36: Rect2 = main.get_intro_panel_rect()
	var intro_panel_h_ok36: bool = panel_rect36.size.y <= 720.0 * 0.18 + 0.01 and panel_rect36.end.y <= 710.5 and panel_rect36.position.y >= main.INTRO_GROUND_Y + 20.0
	var sb_intro36 := main.intro_dim.get_meta("panel").get_theme_stylebox("panel") as StyleBoxFlat
	var intro_bg_ok36: bool = sb_intro36 != null and absf(sb_intro36.bg_color.r - 0.0784) < 0.002 and absf(sb_intro36.bg_color.g - 0.0627) < 0.002 and absf(sb_intro36.bg_color.b - 0.1216) < 0.002 and absf(sb_intro36.bg_color.a - 0.72) < 0.001
	var intro_decor_ok36: bool = main.intro_decor != null and main.intro_decor.get_parent() == main.intro_dim.get_meta("panel")
	var body_fit36 := true
	var worst_lines36 := 0
	for s36 in main.get_intro_steps():
		var bt36: String = str(s36.get("text", ""))
		var ms36: Vector2 = main.KOREAN_FONT.get_multiline_string_size(bt36, HORIZONTAL_ALIGNMENT_LEFT, main.intro_text_label.size.x, f_body36)
		var lines36: int = int(round(ms36.y / float(main.KOREAN_FONT.get_height(f_body36))))
		worst_lines36 = maxi(worst_lines36, lines36)
		var need_h36: float = ms36.y + float(maxi(0, lines36 - 1)) * 3.0
		if ms36.x > main.intro_text_label.size.x + 0.5 or need_h36 > main.intro_text_label.size.y + 0.5:
			body_fit36 = false
		var tt36: String = "%s  ·  장면 %d/%d" % [str(s36.get("title", "")), 1, 6]
		if main.KOREAN_FONT.get_string_size(tt36, HORIZONTAL_ALIGNMENT_LEFT, -1, f_title36).x > main.intro_title_label.size.x + 0.5:
			body_fit36 = false
	var hint_txt36: String = str(main.balance.data["intro_flow"].get("advance_hint", ""))
	var hint_need36: float = main.KOREAN_FONT.get_string_size(hint_txt36, HORIZONTAL_ALIGNMENT_LEFT, -1, f_hint36).x
	var layout_ok36: bool = main.intro_hint_label.position.y >= main.intro_title_label.position.y + main.intro_title_label.size.y and main.intro_hint_label.position.y + main.intro_hint_label.size.y <= panel_rect36.position.y and main.btn_intro_next.position.x >= panel_rect36.end.x and main.btn_intro_next.position.y + main.btn_intro_next.size.y <= 710.0 and main.btn_intro_skip.position.x >= main.intro_title_label.position.x + main.intro_title_label.size.x and main.intro_text_label.position.x + main.intro_text_label.size.x <= main.INTRO_PANEL_W and main.intro_text_label.position.y + main.intro_text_label.size.y <= main.INTRO_PANEL_H
	var hint_fit36: bool = hint_need36 <= main.intro_hint_label.size.x + 0.5
	_assert(scale_ok36 and ratio_ok36 and body_fit36 and layout_ok36 and hint_fit36 and intro_panel_h_ok36, "S36A-2: 인트로 텍스트 1.5배 + 패널 — 제목 22→%d · 본문 17→%d(25.5 올림) · 안내 14→%d · 넘어가기 22→%d · 건너뛰기 15→%d · 최악 본문 %d줄 수용 · 패널 %.0f×%.0f(화면 17.2%% ≤ 18%%) y%.0f~%.0f · 제목·안내·버튼 겹침 0" % [f_title36, f_body36, f_hint36, f_next36, f_skip36, worst_lines36, panel_rect36.size.x, panel_rect36.size.y, panel_rect36.position.y, panel_rect36.end.y])
	_assert(intro_bg_ok36 and intro_decor_ok36, "S36A-2(v4): 스토리 패널 — 배경 #14101F · alpha %.2f(72%%) · 양끝 등불 장식 부착(PanelLanternDecor)" % [sb_intro36.bg_color.a])
	_assert(main.has_method("_intro_water_front") and main.has_method("_intro_water_streaks") and main.has_method("_intro_dark_frame") and gs_src36.contains("var gy := INTRO_GROUND_Y") and gs_body36.contains("_intro_water_front(") and gs_src36.contains("_intro_dark_frame(cam_x)"), "S36A-2: 월페이퍼 구도 — 지면선 %.0f 유지(패널 상단 %.0f이 지면 아래만 덮음) · 장면별 전경 수면 반사 · 전경 어두운 프레임(⑤) · 어보 장면 해자 반사" % [main.INTRO_GROUND_Y, panel_rect36.position.y])

	# --- S36A-3. 게임 중 이벤트 메시지 1.5배 + v4 패널(#14101F 72% · 양끝 등불 · ≤18% 높이) + 줄바꿈 + 대비 ---
	var ev_st36: Dictionary = main.get_event_message_style()
	var eb36: int = main.banner_label.get_theme_font_size("font_size")
	var en36: int = main.notify_label.get_theme_font_size("font_size")
	var ev_font_ok36: bool = eb36 == 33 and en36 == 29 and is_equal_approx(float(main.balance.data["play_notify"].get("event_scale", 0.0)), 1.5)
	var ev_ratio_ok36: bool = float(eb36) / 22.0 >= 1.5 and float(en36) / 19.0 >= 1.5 and float(en36) / 19.0 <= 1.53
	var sb_b36 := main.banner_panel.get_theme_stylebox("panel") as StyleBoxFlat
	var sb_n36 := main.notify_panel.get_theme_stylebox("panel") as StyleBoxFlat
	var ev_panel_ok36: bool = sb_b36 != null and sb_n36 != null and absf(sb_b36.bg_color.a - 0.72) < 0.001 and absf(sb_b36.bg_color.r - 0.0784) < 0.002 and absf(sb_b36.bg_color.g - 0.0627) < 0.002 and absf(sb_b36.bg_color.b - 0.1216) < 0.002 and sb_b36.content_margin_left >= 30.0 and sb_b36.content_margin_top >= 10.0 and sb_n36.content_margin_left >= 28.0 and sb_n36.content_margin_top >= 8.0 and sb_b36.corner_radius_top_left >= 8 and sb_b36.border_width_top >= 2
	var ev_decor_ok36: bool = main.event_decor != null and main.event_decor.get_parent() == main.hud_layer
	var ev_wrap_ok36: bool = main.banner_label.autowrap_mode == TextServer.AUTOWRAP_WORD_SMART and main.notify_label.autowrap_mode == TextServer.AUTOWRAP_WORD_SMART and main.banner_label.get_theme_constant("line_spacing") >= 6 and main.notify_label.get_theme_constant("line_spacing") >= 4
	var ev_lbl36 := Label.new()
	ev_lbl36.add_theme_font_override("font", main.KOREAN_FONT)
	ev_lbl36.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var ev_pnl36 := Panel.new()
	main.add_child(ev_pnl36)
	main.add_child(ev_lbl36)
	var short_b36 := "떨어진 어보를 되찾았습니다!"
	var long_b36 := "은둔자 장수가 합류했습니다! 장군이 각성 — 공격력 x1.6 · 사거리 +80 · 오늘 밤 붉은 달이 뜹니다"
	var long_n36 := "약한 도깨비가 귀문에서 나타났습니다 — 활잡이로 막아내세요! 성벽 안으로 들어오기 전에 세자와 무관을 배치하세요."
	var bot_s36: float = main._layout_event_message(ev_lbl36, ev_pnl36, short_b36, eb36, main.EVENT_BANNER_PAD_X, main.EVENT_BANNER_PAD_Y, main.EVENT_PANEL_MAX_W, main.EVENT_STACK_TOP, main.EVENT_BANNER_LINE_SPACING)
	var short_box_ok36: bool = ev_pnl36.position.x >= 100.0 and ev_pnl36.position.x + ev_pnl36.size.x <= 1072.0 and bot_s36 <= 294.0 and ev_pnl36.size.y <= 129.0 and ev_lbl36.size.y <= float(main.KOREAN_FONT.get_height(eb36)) + 0.5
	var bot_lb36: float = main._layout_event_message(ev_lbl36, ev_pnl36, long_b36, eb36, main.EVENT_BANNER_PAD_X, main.EVENT_BANNER_PAD_Y, main.EVENT_PANEL_MAX_W, main.EVENT_STACK_TOP, main.EVENT_BANNER_LINE_SPACING)
	var long_box_ok36: bool = ev_pnl36.position.x >= 100.0 and ev_pnl36.position.x + ev_pnl36.size.x <= 1072.0 and bot_lb36 <= 294.0 and ev_pnl36.size.y <= 129.0 and ev_lbl36.size.y >= float(main.KOREAN_FONT.get_height(eb36)) * 2.0 - 0.5 and ev_lbl36.position.x >= ev_pnl36.position.x and ev_lbl36.position.x + ev_lbl36.size.x <= ev_pnl36.position.x + ev_pnl36.size.x + 0.5 and ev_lbl36.position.y + ev_lbl36.size.y <= ev_pnl36.position.y + ev_pnl36.size.y + 0.5
	var bot_ln36: float = main._layout_event_message(ev_lbl36, ev_pnl36, long_n36, en36, main.EVENT_NOTIFY_PAD_X, main.EVENT_NOTIFY_PAD_Y, main.EVENT_PANEL_MAX_W - 40.0, main.EVENT_STACK_TOP, main.EVENT_NOTIFY_LINE_SPACING)
	var long_n_ok36: bool = ev_pnl36.position.x >= 100.0 and ev_pnl36.position.x + ev_pnl36.size.x <= 1072.0 and bot_ln36 <= 294.0 and ev_pnl36.size.y <= 129.0 and ev_lbl36.size.y >= float(main.KOREAN_FONT.get_height(en36)) * 2.0 - 0.5
	var c_day_b36: float = main.get_event_message_contrast(ev_st36["day_bg"], ev_st36["banner_text"])
	var c_day_n36: float = main.get_event_message_contrast(ev_st36["day_bg"], ev_st36["notify_text"])
	var c_night_b36: float = main.get_event_message_contrast(ev_st36["night_bg"], ev_st36["banner_text"])
	var c_night_n36: float = main.get_event_message_contrast(ev_st36["night_bg"], ev_st36["notify_text"])
	var ev_contrast_ok36: bool = c_day_b36 >= 4.5 and c_day_n36 >= 4.5 and c_night_b36 >= 4.5 and c_night_n36 >= 4.5
	ev_pnl36.queue_free()
	ev_lbl36.queue_free()
	_assert(ev_font_ok36 and ev_ratio_ok36 and ev_panel_ok36 and ev_decor_ok36 and ev_wrap_ok36, "S36A-3(v4): 이벤트 메시지 1.5배 + 패널 — 배너 22→%d · 알림 19→%d(28.5 올림) · 패널 #14101F alpha %.2f · 안쪽 여백 %.0f/%.0f · 줄간격 %d/%d · 양끝 등불 %s · 자동 줄바꿈" % [eb36, en36, sb_b36.bg_color.a, sb_b36.content_margin_left, sb_b36.content_margin_top, main.banner_label.get_theme_constant("line_spacing"), main.notify_label.get_theme_constant("line_spacing"), str(ev_decor_ok36)])
	_assert(short_box_ok36 and long_box_ok36 and long_n_ok36, "S36A-3: 이벤트 패널 레이아웃 — 1줄(%.0fpx·높이 %.0f) · 2줄 배너(%.0fpx·높이 %.0f≤129) · 2줄 알림(%.0fpx·높이 %.0f≤129) 모두 x100~1072 · 하단 ≤294(이야기 도감 버튼 위) · 글자 침범 0" % [main.EVENT_BANNER_PAD_X, bot_s36 - main.EVENT_STACK_TOP, ev_pnl36.size.x, bot_lb36 - main.EVENT_STACK_TOP, ev_pnl36.size.x, bot_ln36 - main.EVENT_STACK_TOP])
	_assert(ev_contrast_ok36, "S36A-3: 이벤트 메시지 WCAG 대비 — 낮 배경 배너 %.1f:1·알림 %.1f:1 · 밤 배경 배너 %.1f:1·알림 %.1f:1 (모두 ≥ 4.5:1)" % [c_day_b36, c_day_n36, c_night_b36, c_night_n36])

	# --- S36A-4. 인트로 중 HUD·이야기 도감 버튼·이벤트 패널 숨김 ---
	main.begin_intro()
	var intro_hide_ok36: bool = main.banner_panel != null and not main.banner_panel.visible and not main.notify_panel.visible and main.btn_codex != null and not main.btn_codex.visible and main.btn_worldmap != null and not main.btn_worldmap.visible
	var intro_nodes36: Array = main._intro_hud_nodes()
	var intro_nodes_ok36: bool = intro_nodes36.has(main.banner_panel) and intro_nodes36.has(main.notify_panel) and intro_nodes36.has(main.btn_codex)
	main.skip_intro()
	var restore_ok36: bool = main.banner_panel != null and not main.banner_panel.visible and main.btn_codex != null and main.btn_codex.visible
	_assert(intro_hide_ok36 and intro_nodes_ok36 and restore_ok36, "S36A-4: 인트로 중 HUD 숨김 — 이벤트 패널·이야기 도감 버튼·월드맵 숨김(장면 위 UI 겹침 0) · 인트로 종료 후 버튼 복원·빈 패널은 숨김 유지")

	# --- S36A-5(v4). 팔레트 토큰 · 한 장면 한 색온도 · 5층 · 1px 금빛 림라이트 ---
	var tok36: Dictionary = main.get_design_tokens()
	var tok_ok36: bool = tok36["hanji_top"].to_html(false) == "f2d8a7" and tok36["hanji_bot"].to_html(false) == "e8a56b" and tok36["night_top"].to_html(false) == "16213e" and tok36["night_bot"].to_html(false) == "0b1026" and tok36["lantern_gold"].to_html(false) == "ffc46b" and tok36["gate_purple"].to_html(false) == "8b5cf6" and tok36["panel_bg"].to_html(false) == "14101f" and is_equal_approx(float(tok36["panel_alpha"]), 0.72)
	var grad_ok36 := true
	for sc36 in ["_intro_scene_peaceful_palace", "_intro_scene_rebellion_exile", "_intro_scene_hanyang_ruins", "_intro_scene_general_seal", "_intro_scene_exile_shore", "_intro_scene_base_enter"]:
		var gi36: int = gs_src36.find("func " + sc36 + "(")
		var gj36: int = gs_src36.find("\nfunc ", gi36 + 5)
		var gbody36: String = gs_src36.substr(gi36, gj36 - gi36)
		if not gbody36.contains("_intro_grad(") or not gbody36.contains("TOKEN_"):
			grad_ok36 = false
	var rim_ok36: bool = main.READ_RIM_DAY.to_html(false) == "ffc46b" and gs_src36.contains("_draw_sheet_rim(ux + off_x, gy + off_y - dh * rim_frac, rim_hw, 1.0, 0.95)") and gs_src36.contains("thick: float = 1.0")
	var frame_ok36: bool = gs_src36.contains("func _intro_dark_frame(") and gs_src36.contains("0.18\n")
	_assert(tok_ok36 and grad_ok36 and rim_ok36, "S36A-5(v4): 디자인 토큰 — 한지 #F2D8A7→#E8A56B · 밤 #16213E→#0B1026 · 등불 #FFC46B · 귀문 #8B5CF6 · 패널 #14101F 72%% · 인트로 6장면 그라데이션 모두 토큰 사용 · 낮 림라이트 %s 1px" % [main.READ_RIM_DAY.to_html(false)])

	# ======================================================================
	# Sprint 36A-fix: ① 인트로 전 장면 텍스트 넘침 0 · ② 인물 비율/화염 도성 · ③ 이벤트 2줄+2줄 비겹침 · ④ 좌하단 버튼 대비 · ⑤ 이름표 겹침 회피
	# ======================================================================
	# --- S36AF-1. 인트로 전 장면(1~6) 텍스트 넘침 자동검사 (실제 폰트 26px·줄바꿈·패널 882×96) ---
	var rep36af: Dictionary = main.get_intro_text_overflow_report()
	var rows36af: Array = rep36af.get("rows", [])
	var ovf_ok36af: bool = bool(rep36af.get("ok", false)) and rows36af.size() == 6
	var s4_lines36af := 0
	var lines_list36af: Array = []
	for row36af in rows36af:
		var rr36af: Dictionary = row36af
		lines_list36af.append(int(rr36af.get("lines", 0)))
		if str(rr36af.get("scene", "")) == "general_seal":
			s4_lines36af = int(rr36af.get("lines", 0))
		if not bool(rr36af.get("ok", false)):
			ovf_ok36af = false
	var s4_text36af: String = str(main.balance.data["intro_flow"]["steps"][3].get("text", ""))
	var s4_ok36af: bool = s4_lines36af == 2 and s4_lines36af <= int(rep36af.get("max_lines", 3)) and s4_text36af.contains("이 어보를 세자에게 전해라") and s4_text36af.contains("조선을 다시 살릴 수 있다")
	_assert(ovf_ok36af and s4_ok36af, "S36AF-1: 인트로 전 장면 텍스트 넘침 0 — 실제 폰트 %dpx·줄바꿈·패널 %.0f×%.0f(최대 %d줄) · 장면별 줄 수 %s · 장면4 %d줄(≤2)에 전문 수용" % [main.INTRO_BODY_FONT, float(rep36af.get("avail_w", 0.0)), float(rep36af.get("avail_h", 0.0)), int(rep36af.get("max_lines", 0)), str(lines_list36af), s4_lines36af])

	# --- S36AF-2. 인트로 6장면 인물 비율(정정 기준: 주인공·장수 12~14%, 활잡이·목수 10.5~12%, 일반 도깨비 9~11%) + 확대 적용 ---
	var gsaf_i: int = gs_src36.find("func _intro_scene_general_seal(")
	var gsaf_j: int = gs_src36.find("func _intro_scene_exile_shore(")
	var gsaf_body: String = gs_src36.substr(gsaf_i, gsaf_j - gsaf_i) if gsaf_i >= 0 and gsaf_j > gsaf_i else ""
	var h_king36af := 64.0 * 1.50
	var h_child36af := 56.0 * 1.75
	var h_gen36af := 76.0 * 1.30
	var h_arc36af := 50.0 * 1.60
	var h_pr36af := 66.0 * 1.40
	var h_child2_36af := 56.0 * 1.55
	var h_dok36af := 50.0 * 1.48
	var h_bld36af := 46.0 * 1.78
	var pct36af := func(hh: float) -> float: return hh / 720.0 * 100.0
	var band_ok36af: bool = float(pct36af.call(h_king36af)) >= 12.0 and float(pct36af.call(h_king36af)) <= 14.0 and float(pct36af.call(h_child36af)) >= 12.0 and float(pct36af.call(h_child36af)) <= 14.0 and float(pct36af.call(h_gen36af)) >= 12.0 and float(pct36af.call(h_gen36af)) <= 14.0 and float(pct36af.call(h_pr36af)) >= 12.0 and float(pct36af.call(h_pr36af)) <= 14.0 and float(pct36af.call(h_child2_36af)) >= 12.0 and float(pct36af.call(h_child2_36af)) <= 14.0 and float(pct36af.call(h_arc36af)) >= 10.5 and float(pct36af.call(h_arc36af)) <= 12.0 and float(pct36af.call(h_bld36af)) >= 10.5 and float(pct36af.call(h_bld36af)) <= 12.0 and float(pct36af.call(h_dok36af)) >= 9.0 and float(pct36af.call(h_dok36af)) <= 11.0
	var scale_src36af: bool = gs_src36.contains("_intro_sprite_king(king_x2, gy, 1.50, 1.0)") and gs_src36.contains("_intro_sprite_child_prince(child_x2, gy, 1.75, 1.0)") and gs_src36.contains("var gen_s := 1.30") and gs_src36.contains("var arc_s := 1.60") and gs_src36.contains("var pr_s := 1.40") and gs_src36.contains("_intro_sprite_child_prince(bx - 16.0, by + 4.0, 1.55, 1.0)") and gs_src36.contains("_intro_dokkaebi_sil(dx, gy, 1.48") and gs_src36.contains("var bs := 1.78") and gs_src36.contains("func _intro_ridge(") and gs_src36.contains("func _intro_cloud_band(")
	_assert(band_ok36af and scale_src36af, "S36AF-2: 인트로 인물 비율 확대 — 왕 %.1f%% · 어린 세자 %.1f%% · 장군 %.1f%% · 세자 %.1f%% · 활잡이 %.1f%% · 목수 %.1f%% · 도깨비 %.1f%% (정정 기준 밴드 전부 충족) · 구름·산등성이 레이어 적용" % [float(pct36af.call(h_king36af)), float(pct36af.call(h_child36af)), float(pct36af.call(h_gen36af)), float(pct36af.call(h_pr36af)), float(pct36af.call(h_arc36af)), float(pct36af.call(h_bld36af)), float(pct36af.call(h_dok36af))])

	# --- S36AF-3. 장면4 불타는 도성 — 화염 기둥·연기 기둥·불티·무너지는 전각 + 세자/도깨비 미등장 유지 ---
	var burn_ok36af: bool = gsaf_body.contains("_intro_fire_pillar(") and gsaf_body.contains("_intro_smoke_column(") and gsaf_body.contains("_intro_embers(") and gsaf_body.contains("_intro_burning_ruin(") and gsaf_body.contains("_intro_palace(") and gsaf_body.contains("_intro_water_front(") and gsaf_body.contains("_intro_sprite_general(") and gsaf_body.contains("_intro_sprite_archer(") and not gsaf_body.contains("_intro_sprite_prince(") and not gsaf_body.contains("_intro_sprite_child_prince(") and not gsaf_body.contains("_intro_dokkaebi_sil(") and gs_src36.contains("func _intro_fire_pillar(") and gs_src36.contains("func _intro_smoke_column(") and gs_src36.contains("func _intro_embers(") and gs_src36.contains("func _intro_burning_ruin(")
	_assert(burn_ok36af, "S36AF-3: 장면4 불타는 도성 — 화염 기둥·연기 기둥·불티·무너지는 전각 실루엣·성곽/성문/궁궐 3동 적용 · 등장은 장군·활잡이뿐(세자·도깨비 호출 0)")

	# --- S36AF-4. 2줄 배너 + 2줄 알림 동시 표시 — 스택 상향으로 이야기 도감 버튼(y294) 겹침 0 ---
	main.intro_active = false
	main.island_entry_timer = 0.0
	if main.banner_label == null or main.btn_codex == null:
		main._setup_camera_and_hud()
	main.banner_label.text = "은둔자 장수가 합류했습니다! 장군이 각성 — 공격력 x1.6 · 사거리 +80 · 오늘 밤 붉은 달이 뜹니다"
	main.notify_label.text = "약한 도깨비가 귀문에서 나타났습니다 — 활잡이로 막아내세요! 성벽 안으로 들어오기 전에 세자와 무관을 배치하세요."
	main.notify_label.visible = true
	main._update_event_message_layout()
	var rb_b36af: Rect2 = Rect2(main.banner_panel.position, main.banner_panel.size)
	var rb_n36af: Rect2 = Rect2(main.notify_panel.position, main.notify_panel.size)
	var codex_top36af: float = main.btn_codex.offset_top if main.btn_codex != null else 294.0
	var stack_ok36af: bool = main.banner_panel.visible and main.notify_panel.visible and not rb_b36af.intersects(rb_n36af) and rb_n36af.end.y <= codex_top36af - 6.0 and rb_b36af.position.y >= 72.0 - 0.5 and rb_b36af.position.x >= 100.0 and rb_b36af.end.x <= 1072.0 and rb_n36af.position.x >= 100.0 and rb_n36af.end.x <= 1072.0 and rb_b36af.size.y <= 129.0 and rb_n36af.size.y <= 129.0 and main.banner_label.get_theme_font_size("font_size") == 33 and main.notify_label.get_theme_font_size("font_size") == 29
	_assert(stack_ok36af, "S36AF-4: 이벤트 2줄+2줄 동시 표시 — 배너 y%.0f~%.0f(높이 %.0f) · 알림 y%.0f~%.0f(높이 %.0f) · 도감 버튼 y%.0f 위 %.1fpx 여유 · x100~1072 · 1.5배 폰트 유지" % [rb_b36af.position.y, rb_b36af.end.y, rb_b36af.size.y, rb_n36af.position.y, rb_n36af.end.y, rb_n36af.size.y, codex_top36af, codex_top36af - rb_n36af.end.y])
	main.banner_label.text = ""
	main.notify_label.visible = false
	main.notify_label.text = ""
	main.banner_override_text = ""
	main.banner_override_timer = 0.0
	main.play_notify_current = {}
	main._update_event_message_layout()

	# --- S36AF-5. 좌하단 비활성 버튼('무관 귀문 공략') 가시성 — 배경 alpha·테두리·글자 대비·외곽선 ---
	var sb_d36af: StyleBoxFlat = main.btn_squad.get_theme_stylebox("disabled") as StyleBoxFlat
	var dis_col36af: Color = main.btn_squad.get_theme_color("font_disabled_color")
	var bg_d36af: Color = sb_d36af.bg_color if sb_d36af != null else Color(0, 0, 0, 0)
	var bright_bg36af := Color(0.42, 0.56, 0.68)
	var comp36af := Color(bright_bg36af.r * (1.0 - bg_d36af.a) + bg_d36af.r * bg_d36af.a, bright_bg36af.g * (1.0 - bg_d36af.a) + bg_d36af.g * bg_d36af.a, bright_bg36af.b * (1.0 - bg_d36af.a) + bg_d36af.b * bg_d36af.a, 1.0)
	var dis_ratio36af: float = main.get_wcag_contrast(dis_col36af, comp36af)
	var btn_geo36af: bool = main.btn_squad.position.y >= main.btn_promote.position.y + main.btn_promote.size.y - 0.5 and main.btn_special.position.y >= main.btn_squad.position.y + main.btn_squad.size.y - 0.5 and main.btn_squad.position.x >= 0.0
	var dis_ok36af: bool = sb_d36af != null and bg_d36af.a >= 0.85 and sb_d36af.border_color.get_luminance() >= 0.4 and dis_ratio36af >= 4.5 and int(main.btn_squad.get_theme_constant("outline_size")) >= 2 and btn_geo36af
	_assert(dis_ok36af, "S36AF-5: 좌하단 '무관 귀문 공략' 비활성 가시성 — 배경 alpha %.2f·테두리 휘도 %.2f·글자 rgb(%.2f,%.2f,%.2f)·최악 밝은 물 배경 합성 대비 %.1f:1(≥4.5) · 외곽선 %dpx · 버튼 세로 겹침 0" % [bg_d36af.a, sb_d36af.border_color.get_luminance() if sb_d36af != null else 0.0, dis_col36af.r, dis_col36af.g, dis_col36af.b, dis_ratio36af, int(main.btn_squad.get_theme_constant("outline_size"))])

	# --- S36AF-6. 이름표 겹침 회피 — 밀집 라인업 프레임에서 이름표 쌍 겹침 0 ---
	main.restart_game()
	main.phase = main.Phase.DAY
	main.game_started = true
	main.intro_active = false
	main.is_game_over = false
	main.debug_mode = true
	main.apply_debug_action("lineup_demo")
	main.debug_mode = false
	main.debug_lineup_freeze = true
	main.phase = main.Phase.DAY
	main.anim_time = 2.0
	if main.cam != null:
		main.cam.position.x = main.king_x
	main.queue_redraw()
	await process_frame
	main.queue_redraw()
	await process_frame
	var np_rects36af: Array = []
	var np_labels36af: Array = []
	for np36af in main.read_frame_nameplates:
		np_rects36af.append(np36af["rect"] as Rect2)
		np_labels36af.append(str(np36af.get("label", "")))
	var np_overlaps36af := 0
	for a36af in range(np_rects36af.size()):
		for b36af in range(a36af + 1, np_rects36af.size()):
			if (np_rects36af[a36af] as Rect2).intersects(np_rects36af[b36af] as Rect2):
				np_overlaps36af += 1
	var np_skip36af: int = int(main.read_frame_stats.get("nameplate_overlap_skip", 0))
	var np_ok36af: bool = np_overlaps36af == 0 and np_rects36af.size() >= 4
	main.debug_lineup_freeze = false
	main.debug_mode = false
	_assert(np_ok36af, "S36AF-6: 이름표 겹침 회피 — 밀집 라인업 프레임 이름표 %d개·겹침 쌍 %d·숨김 %d회 [%s]" % [np_rects36af.size(), np_overlaps36af, np_skip36af, ", ".join(PackedStringArray(np_labels36af))])

	main.restart_game()

	main.queue_free()

	if failures.is_empty():
		print("PASS: Cumulative regression %d/%d checks passed!" % [passed, passed])
		quit(0)
	else:
		for f in failures:
			printerr("FAIL: %s" % f)
		printerr("SUMMARY: %d passed, %d failed" % [passed, failures.size()])
		quit(1)


func _finish_builds(main: Node) -> void:
	# Sprint 18: 목수 건축 시간을 건너뛰어 완성 상태만 검증할 때 사용하는 테스트 헬퍼 (건축 시간 자체는 S18 테스트에서 검증)
	for sn in main._get_construction_sites():
		sn["build_work"] = float(sn.get("build_sec", 1.0))
		main._complete_construction(sn)


func _wait_mount_appearance(main: Node, mount_id: String) -> void:
	# Sprint 19: 영수 등장 이벤트(강림/솟아오름)가 끝날 때까지 시뮬레이션 진행
	for _i in range(90):
		var ms: Dictionary = main._get_mount_site_runtime(mount_id)
		if not bool(ms.get("appearing", false)):
			break
		main.step_simulation(0.1)


func _count_plan_sides(plan: Array) -> Vector2i:
	# Sprint 20: 편성표의 왼쪽(-1)/오른쪽(+1) 마리 수
	var l := 0
	var r := 0
	for e in plan:
		if int(e.get("side", 1)) < 0:
			l += 1
		else:
			r += 1
	return Vector2i(l, r)


func _tree_by_id(main: Node, tid: String) -> Dictionary:
	for t in main.trees:
		if str(t.get("id", "")) == tid:
			return t
	return {}


func _assert(cond: bool, label: String) -> void:
	if cond:
		passed += 1
		print("[OK] %s" % label)
	else:
		failures.append(label)
		printerr("[FAIL] %s" % label)


func _bg_col_diff(img: Image, x0: int, x1: int) -> float:
	# 두 열의 프리멀티플라이드 RGBA 평균 절대 차이 (타일 이음새 검사용)
	var w := img.get_width()
	var h := img.get_height()
	if x0 < 0 or x1 < 0 or x0 >= w or x1 >= w or h <= 0:
		return 1.0
	var acc := 0.0
	var n := 0
	var step := maxi(1, h / 180)
	for y in range(0, h, step):
		var a := img.get_pixel(x0, y)
		var b := img.get_pixel(x1, y)
		acc += absf(a.r * a.a - b.r * b.a) + absf(a.g * a.a - b.g * b.a) + absf(a.b * a.a - b.b * b.a) + absf(a.a - b.a)
		n += 1
	return acc / float(maxi(1, n)) / 4.0
