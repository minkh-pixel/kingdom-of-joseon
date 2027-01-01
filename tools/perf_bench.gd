extends SceneTree
## 킹덤오브조선 Sprint 30 성능 벤치마크 (헤드리스)
## 사용법:
##   godot4 --headless --fixed-fps 60 --path . --script res://tools/perf_bench.gd -- --counts=10,30,60,100,160 --frames=120 --modes=day,night --out=/tmp/perf.json
##
## 헤드리스(--headless)에서도 _draw() 가 실제로 호출되므로(더미 렌더러), 프레임 안의
## 작업 시간을 직접 잰다:
##   PreStamp._process  → t0
##   main._process      → 시뮬레이션 + HUD + queue_redraw
##   PostStamp._process → t1   (process_ms = t1 - t0)
##   main._draw         → 화면 그리기 명령 생성
##   PostStamp._draw    → t2   (draw_ms = t2 - t1)
## 프레임 간 대기(수면) 시간은 측정에서 빠진다.
##
## 측정값
##   sim_ms    : main.step_simulation(1/60) 1회 평균 (순수 시뮬레이션, 직접 호출)
##   process_ms: 엔진 프레임에서 main._process() 1회 평균 (시뮬레이션 + HUD)
##   draw_ms   : main._draw() 1회 평균 (그리기 명령 생성 비용)
##   frame_ms  : process_ms + draw_ms (프레임 CPU 작업, 헤드리스 더미 렌더러 기준)

var counts: Array[int] = [10, 30, 60, 100, 160]
var frame_n := 120
var sim_n := 240
var modes: Array[String] = ["day", "night"]
var out_path := ""
var profile_flag := false
var results: Array = []

var cur_t0 := 0
var cur_t1 := 0
var samples: Array = []
var cur_main: Node2D = null
var cur_phase := 0


func before_frame() -> void:
	if cur_main != null and is_instance_valid(cur_main):
		_stabilize(cur_main)


func _stabilize(m: Node2D) -> void:
	# 벤치마크 도중 게임오버·페이즈 전환·방랑자 추가 스폰으로 개체 수가 흔들리지 않게 고정
	m.is_game_over = false
	m.game_started = true
	m.village_collapse_triggered = false
	m.village_collapse_timer = 0.0
	m.has_royal_seal = true
	m.royal_seal_dropped = false
	if m.king_coins < 10:
		m.king_coins = 10
	m.phase = cur_phase
	m.phase_timer = 99999.0
	m.wave_spawn_queue = 0
	m.night_dokkaebi_spawned = 0
	m.camp_respawn_timer = 1.0e9
	m.wildlife_respawn_timer = 1.0e9
	m.campfire_wildlife_timer = 1.0e9


class PreStamp extends Node2D:
	var bench: Object
	func _process(_d: float) -> void:
		bench.before_frame()
		bench.cur_t0 = Time.get_ticks_usec()


class PostStamp extends Node2D:
	var bench: Object
	func _process(_d: float) -> void:
		bench.cur_t1 = Time.get_ticks_usec()
		queue_redraw()
	func _draw() -> void:
		var t2 := Time.get_ticks_usec()
		bench.samples.append([float(bench.cur_t1 - bench.cur_t0) / 1000.0, float(t2 - bench.cur_t1) / 1000.0, float(t2 - bench.cur_t0) / 1000.0])


func _init() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--counts="):
			counts.clear()
			for s in arg.substr(9).split(","):
				counts.append(int(s))
		elif arg.begins_with("--frames="):
			frame_n = int(arg.substr(9))
		elif arg.begins_with("--sim="):
			sim_n = int(arg.substr(6))
		elif arg.begins_with("--modes="):
			modes.clear()
			for s in arg.substr(8).split(","):
				modes.append(s)
		elif arg.begins_with("--out="):
			out_path = arg.substr(6)
		elif arg == "--profile":
			profile_flag = true
	await process_frame
	print("PERF_BENCH start counts=%s frames=%d sim=%d modes=%s" % [str(counts), frame_n, sim_n, str(modes)])
	for mode in modes:
		for c in counts:
			await _run_case(mode, c)
	print("PERF_BENCH_JSON_BEGIN")
	print(JSON.stringify({"engine": "godot 4.8 headless", "frames": frame_n, "sim_frames": sim_n, "results": results}))
	print("PERF_BENCH_JSON_END")
	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		if f != null:
			f.store_string(JSON.stringify({"engine": "godot 4.8 headless", "frames": frame_n, "sim_frames": sim_n, "results": results}, "  "))
			f.close()
	_print_table()
	quit(0)


func _print_table() -> void:
	print("MODE   N  units dok   sim_ms  process_ms  draw_ms  frame_ms  fps(60Hz대비 frame_ms)")
	for r in results:
		var fr := float(r["frame_ms"])
		print("%-5s %4d %5d %4d  %6.3f  %10.3f  %7.3f  %8.3f  %5.1f" % [str(r["mode"]), int(r["n"]), int(r["units"]), int(r["dokkaebis"]), float(r["sim_ms"]), float(r["process_ms"]), float(r["draw_ms"]), fr, 1000.0 / maxf(0.001, fr)])


func _run_case(mode: String, n: int) -> void:
	var main := _make_game(n, mode)
	if profile_flag and "perf_on" in main:
		main.perf_on = false
	var pre := PreStamp.new()
	pre.bench = self
	var post := PostStamp.new()
	post.bench = self
	# 순서: pre → main → post (root 자식 순서 = 처리·그리기 순서)
	root.add_child(pre)
	root.move_child(pre, 0)
	root.remove_child(main)
	root.add_child(main)
	root.add_child(post)
	# 워밍업: 몇 프레임 돌려 상태를 안정화
	for _i in range(6):
		main.step_simulation(1.0 / 60.0)
	# 1) 순수 시뮬레이션 비용 (호출 시간만 재고, 호출 사이 상태 고정은 측정 밖)
	var use_prof := profile_flag and "perf_on" in main
	if use_prof:
		main.perf_t.clear()
		main.perf_on = true
	var sim_usec := 0
	for _i in range(sim_n):
		_stabilize(main)
		var ts := Time.get_ticks_usec()
		main.step_simulation(1.0 / 60.0)
		sim_usec += Time.get_ticks_usec() - ts
	var sim_ms := float(sim_usec) / float(sim_n) / 1000.0
	if use_prof:
		main.perf_on = false
		var items: Array = []
		var acc := 0
		for k in main.perf_t.keys():
			items.append([str(k), float(main.perf_t[k]) / float(sim_n) / 1000.0])
			acc += float(main.perf_t[k])
		items.sort_custom(func(a, b): return a[1] > b[1])
		print("  PROFILE %s n=%d total_step=%.3fms measured_sum=%.3fms" % [mode, n, sim_ms, acc / float(sim_n) / 1000.0])
		for it in items:
			print("    %-18s %7.3f ms  (%4.1f%%)" % [it[0], it[1], 100.0 * it[1] / maxf(0.001, sim_ms)])
	# 2) 엔진 프레임(그리기 포함)
	samples.clear()
	for _i in range(8):
		await process_frame
	samples.clear()
	for _i in range(frame_n):
		await process_frame
	var proc_ms := _avg(samples, 0)
	var draw_ms := _avg(samples, 1)
	var frame_ms := _avg(samples, 2)
	if profile_flag and "perf_on" in main:
		# 그리기 포함 프레임의 세부 구간 계측 (_draw 안의 _perf 마커 포함)
		main.perf_t.clear()
		main.perf_on = true
		for _i in range(20):
			await process_frame
		main.perf_on = false
		var ditems: Array = []
		var dacc := 0.0
		for k in main.perf_t.keys():
			ditems.append([str(k), float(main.perf_t[k]) / 20.0 / 1000.0])
			dacc += float(main.perf_t[k])
		ditems.sort_custom(func(a, b): return a[1] > b[1])
		print("  DRAW_PROFILE %s n=%d frame_work=%.3fms (process+draw) sum_markers=%.3fms" % [mode, n, frame_ms, dacc / 20.0 / 1000.0])
		for it in ditems:
			print("    D %-26s %7.3f ms" % [it[0], it[1]])
	# 3) 그리기 제외 확인용(visible=false) — 참고값
	main.visible = false
	samples.clear()
	for _i in range(8):
		await process_frame
	samples.clear()
	for _i in range(frame_n / 2):
		await process_frame
	var proc_nd := _avg(samples, 0)
	main.visible = true
	var rec := {
		"mode": mode, "n": n, "units": main.units.size(), "dokkaebis": main.dokkaebis.size(), "wildlife": main.wildlife.size(),
		"sim_ms": snappedf(sim_ms, 0.001), "process_ms": snappedf(proc_ms, 0.001), "draw_ms": snappedf(draw_ms, 0.001),
		"frame_ms": snappedf(frame_ms, 0.001), "process_nodraw_ms": snappedf(proc_nd, 0.001),
	}
	results.append(rec)
	print("CASE %s n=%d units=%d dok=%d wildlife=%d | sim=%.3fms process=%.3fms (nodraw proc=%.3fms) draw=%.3fms frame=%.3fms" % [mode, n, int(rec["units"]), int(rec["dokkaebis"]), int(rec["wildlife"]), sim_ms, proc_ms, proc_nd, draw_ms, frame_ms])
	cur_main = null
	pre.queue_free()
	post.queue_free()
	main.queue_free()
	await process_frame
	await process_frame


func _avg(s: Array, idx: int) -> float:
	if s.is_empty():
		return 0.0
	var skip := int(float(s.size()) * 0.1)
	var sum := 0.0
	var cnt := 0
	for i in range(skip, s.size()):
		sum += float((s[i] as Array)[idx])
		cnt += 1
	return sum / float(maxi(1, cnt))


func _make_game(n: int, mode: String) -> Node2D:
	seed(20260101)
	var scene: PackedScene = load("res://scenes/Main.tscn")
	var main: Node2D = scene.instantiate()
	main.is_headless_test = true
	root.add_child(main)
	main._ready()
	main.has_quarry_tech = true
	main.is_headless_test = false
	main.start_new_game()
	main.finish_intro(true)
	main.king_invuln = 999999.0
	main.king_coins = 10
	# 중반부 대표 상태: 본진 2단계, 안쪽 성벽 2단계, 망루 1단계, 논 4칸 건설
	main.town_center["tier"] = 2
	var hp_arr: Array = main.balance.get_value("walls", "hp_by_tier", [0, 30, 70, 140])
	var inner_walls := 0
	for w in main.walls:
		if bool(w.get("outer", false)):
			continue
		w["tier"] = mini(2, hp_arr.size() - 1)
		w["max_hp"] = float(hp_arr[mini(2, hp_arr.size() - 1)])
		w["hp"] = float(w["max_hp"])
		inner_walls += 1
		if inner_walls >= 2:
			break
	for t in main.towers:
		if not bool(t.get("field", false)) and int(t.get("tier", 0)) == 0:
			t["tier"] = 1
			break
	for fp in main.farm_plots:
		fp["built"] = true
	# 백성 구성: 활잡이 25% · 목수 8% · 농민 8% · 평민 25% · 무관 8% · 부랑자 25%
	main.units.clear()
	var jobs: Array = [main.Job.ARCHER, main.Job.ARCHER, main.Job.ARCHER, main.Job.BUILDER, main.Job.FARMER, main.Job.PEASANT, main.Job.PEASANT, main.Job.PEASANT, main.Job.OFFICER, main.Job.VAGRANT, main.Job.VAGRANT, main.Job.VAGRANT]
	var n_units := n
	if mode == "night":
		n_units = maxi(4, int(round(float(n) * 0.5)))
	for i in range(n_units):
		var job: int = jobs[i % jobs.size()]
		var x := _spread_x(i, n_units, -700.0, 700.0)
		if mode == "night":
			x = _spread_x(i, n_units, -640.0, 640.0)
		main._spawn_unit(job, x)
	if mode == "night":
		cur_phase = main.Phase.NIGHT
		main.phase = main.Phase.NIGHT
		main.phase_timer = 99999.0
		main.wave_spawn_queue = 0
		main.tonight_wave_plan.clear()
		main.brute_spawn_queue.clear()
		main.brute_spawn_index = 0
		main.night_dokkaebi_spawned = 0
		var variants: Array = ["", "", "", "swift", "brute", "flyer"]
		for i in range(n):
			var side := -1 if i % 2 == 0 else 1
			var vid: String = str(variants[i % variants.size()])
			main._spawn_dokkaebi(side, vid)
			if main.dokkaebis.size() > 0:
				var e: Dictionary = main.dokkaebis[main.dokkaebis.size() - 1]
				# 양쪽 성벽 앞 ~ 바깥 (700~1180)에 배치 — 실제 밤 웨이브처럼 좌우 동시 압박
				var frac := float(i / 2) / float(maxi(1, (n / 2) - 1))
				e["x"] = float(side) * (700.0 + frac * 480.0)
				e["hp"] = 1.0e6
				e["max_hp"] = 1.0e6
	else:
		cur_phase = main.Phase.DAY
		main.phase_timer = 99999.0
	cur_main = main
	return main


func _spread_x(i: int, total: int, lo: float, hi: float) -> float:
	if total <= 1:
		return (lo + hi) * 0.5
	return lo + (hi - lo) * float(i) / float(total - 1)
