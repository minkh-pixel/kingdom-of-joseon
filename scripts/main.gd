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
const KOREAN_FONT: Font = preload("res://assets/fonts/JoseonGothic-Regular.ttf")
const AUTOSAVE_PATH := "user://save.json"

enum Phase { DAY, DUSK_WARNING, NIGHT, DAWN_SUMMARY }
enum Job { VAGRANT, PEASANT, ARCHER, BUILDER, FARMER, OFFICER }
enum GeneralState { FOLLOW_KING, DEFEND_WEAK_WALL, WARN_IMPULSE, IMPULSE_CHASE }
const SLOT_UNASSIGNED := -99  # Sprint 27: 방어선 슬롯 미배정 센티널


## Sprint 13: 섬 월드맵 캔버스 (바다·섬 윤곽·항로·해금 표시)
class WorldMapCanvas extends Control:
	signal island_pressed(index: int)
	var islands: Array = []
	var current_idx: int = 0
	var anim_t: float = 0.0
	var font: Font
	var roadmap_text: String = ""
	# Sprint 35: 하단 섬별 정보 카드(world_map.island_desc + regions[i].unlock_features) — 지도 영역은 상단으로 압축
	var info_cards_drawn := 0
	const INFO_TOP := 342.0
	const INFO_MARGIN := 10.0
	const INFO_GAP := 8.0
	const MAP_RECT_X := 90.0
	const MAP_RECT_Y := 60.0
	const MAP_RECT_W := 940.0
	const MAP_RECT_H := 230.0
	# 섬 표시 좌표(상단 지도 영역) — 섬끼리·이름표·하단 정보 카드(342px~)와 겹치지 않는 고정 배치
	const MAP_DISPLAY_POS := [Vector2(240.0, 164.0), Vector2(592.0, 126.0), Vector2(412.0, 230.0), Vector2(856.0, 196.0)]

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		clip_contents = true

	func _process(delta: float) -> void:
		if is_visible_in_tree():
			anim_t += delta
			queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		var pos := Vector2(-1.0, -1.0)
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			pos = event.position
		elif event is InputEventScreenTouch and event.pressed:
			pos = event.position
		if pos.x >= 0.0:
			for i in range(islands.size()):
				var isl: Dictionary = islands[i]
				if pos.distance_to(get_island_display_pos(isl)) <= 68.0:
					island_pressed.emit(i)
					accept_event()
					return

	func get_map_display_rect() -> Rect2:
		return Rect2(MAP_RECT_X, MAP_RECT_Y, MAP_RECT_W, MAP_RECT_H)

	func get_island_display_pos(isl: Dictionary) -> Vector2:
		# 상단 지도 영역 표시 좌표 — 섬·이름표·정보 카드가 서로 겹치지 않는 고정 배치(4섬)
		var idx := int(isl.get("index", -1))
		if idx >= 0 and idx < MAP_DISPLAY_POS.size():
			return MAP_DISPLAY_POS[idx]
		var mr := get_map_display_rect()
		var fx := clampf(float(isl.get("x", 0.0)) / 1120.0, 0.0, 1.0)
		var fy := clampf(float(isl.get("y", 0.0)) / 520.0, 0.0, 1.0)
		return Vector2(mr.position.x + fx * mr.size.x, mr.position.y + fy * mr.size.y)

	func wrap_text_lines(text: String, max_width: float, font_size: int) -> Array:
		var out: Array = []
		if text == "":
			return out
		for para in text.split("\n"):
			if font == null:
				out.append(para)
				continue
			var cur := ""
			for ch in para:
				var trial := cur + ch
				if cur != "" and font.get_string_size(trial, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > max_width:
					var cut := cur.rfind(" ")
					if cut > 0 and cut >= int(cur.length() * 0.55):
						out.append(cur.substr(0, cut))
						cur = cur.substr(cut + 1) + ch
					else:
						out.append(cur)
						cur = ch
				else:
					cur = trial
			if cur != "":
				out.append(cur)
		return out

	func get_info_cards_layout() -> Array:
		# Sprint 35: 섬별 정보 카드(하단 4열) — world_map.island_desc + regions[i].unlock_features. 겹침 0·텍스트 높이 검증용 순수 레이아웃
		var w := size.x if size.x > 0.0 else 1120.0
		var h := size.y if size.y > 0.0 else 520.0
		var n := islands.size()
		var out: Array = []
		if n <= 0:
			return out
		var cw := (w - INFO_MARGIN * 2.0 - INFO_GAP * float(n - 1)) / float(n)
		var ch := h - INFO_TOP - 8.0
		var text_w := cw - 16.0
		for i in range(n):
			var isl: Dictionary = islands[i]
			var rect := Rect2(INFO_MARGIN + float(i) * (cw + INFO_GAP), INFO_TOP, cw, ch)
			var header := ("%s %s" % [str(isl.get("stage_label", "")), str(isl.get("name", ""))]).strip_edges()
			var desc_lines: Array = wrap_text_lines(str(isl.get("desc", "")), text_w, 13)
			var feats: Array = []
			for f in (isl.get("unlock_features", []) as Array):
				feats.append(str(f))
			var feat_text := ""
			if not feats.is_empty():
				feat_text = "해금: " + " · ".join(PackedStringArray(feats))
			var feat_lines: Array = wrap_text_lines(feat_text, text_w, 11)
			var total_h := 8.0 + 18.0 + float(desc_lines.size()) * 15.0 + (3.0 if not desc_lines.is_empty() else 0.0) + float(feat_lines.size()) * 13.0 + 4.0
			out.append({
				"index": i, "rect": rect, "header": header, "desc": str(isl.get("desc", "")),
				"desc_lines": desc_lines, "features": feats, "feat_text": feat_text, "feat_lines": feat_lines,
				"text_height": total_h, "fits": total_h <= ch,
			})
		return out

	func _draw_info_cards() -> void:
		info_cards_drawn = 0
		if font == null:
			return
		for c in get_info_cards_layout():
			var rect: Rect2 = c["rect"]
			var isl: Dictionary = islands[int(c["index"])]
			var st := str(isl.get("status", "locked"))
			var border := Color(0.50, 0.54, 0.60, 0.80)
			var header_col := Color(0.78, 0.82, 0.88)
			if st == "current":
				border = Color(1.0, 0.86, 0.42, 0.95)
				header_col = Color(1.0, 0.92, 0.66)
			elif st == "available":
				border = Color(0.62, 0.96, 0.66, 0.90)
				header_col = Color(0.84, 0.98, 0.84)
			draw_rect(rect, Color(0.04, 0.07, 0.10, 0.88))
			draw_rect(rect, border, false, 2.0)
			var tx := rect.position.x + 8.0
			var ty := rect.position.y + 19.0
			draw_string(font, Vector2(tx, ty), str(c["header"]), HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 16.0, 13, header_col)
			ty += 15.0
			for dl in (c["desc_lines"] as Array):
				draw_string(font, Vector2(tx, ty), str(dl), HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 16.0, 13, Color(0.92, 0.93, 0.90, 0.95))
				ty += 15.0
			if not (c["feat_lines"] as Array).is_empty():
				ty += 2.0
				for fl in (c["feat_lines"] as Array):
					draw_string(font, Vector2(tx, ty), str(fl), HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 16.0, 11, Color(0.80, 0.90, 0.78, 0.95))
					ty += 13.0
			info_cards_drawn += 1

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w <= 0.0 or h <= 0.0:
			return
		var sea_top := Color(0.08, 0.26, 0.36)
		var sea_bot := Color(0.04, 0.14, 0.24)
		var bands := 8
		for b in range(bands):
			var t := float(b) / float(bands - 1)
			draw_rect(Rect2(0.0, float(b) * h / float(bands), w, h / float(bands) + 1.5), sea_top.lerp(sea_bot, t))
		for i in range(26):
			var wy := 24.0 + float((i * 59) % int(maxf(1.0, h - 40.0)))
			var wx := fmod(float(i * 173) + anim_t * (8.0 + float(i % 4) * 3.0), w + 160.0) - 80.0
			var wl := 46.0 + float((i * 13) % 60)
			draw_rect(Rect2(wx, wy, wl, 2.0), Color(0.60, 0.84, 0.90, 0.10 + 0.04 * sin(anim_t * 1.4 + float(i))))
		draw_rect(Rect2(4.0, 4.0, w - 8.0, h - 8.0), Color(0.86, 0.70, 0.40, 0.55), false, 2.5)
		var cc := Vector2(w - 110.0, 96.0)
		draw_circle(cc, 38.0, Color(0.84, 0.72, 0.46, 0.14))
		draw_arc(cc, 38.0, 0.0, TAU, 28, Color(0.90, 0.80, 0.52, 0.55), 2.0)
		draw_colored_polygon(PackedVector2Array([Vector2(cc.x, cc.y - 30.0), Vector2(cc.x + 7.0, cc.y), Vector2(cc.x, cc.y + 30.0), Vector2(cc.x - 7.0, cc.y)]), Color(0.92, 0.40, 0.30, 0.75))
		draw_colored_polygon(PackedVector2Array([Vector2(cc.x - 30.0, cc.y), Vector2(cc.x, cc.y - 7.0), Vector2(cc.x + 30.0, cc.y), Vector2(cc.x, cc.y + 7.0)]), Color(0.86, 0.80, 0.60, 0.55))
		if font != null:
			draw_string(font, cc + Vector2(-10.0, -44.0), "북", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1.0, 0.90, 0.66, 0.85))

		if current_idx >= 0 and current_idx < islands.size():
			var cur: Dictionary = islands[current_idx]
			var cpos := get_island_display_pos(cur)
			for i in range(islands.size()):
				if i == current_idx:
					continue
				var isl2: Dictionary = islands[i]
				var ipos := get_island_display_pos(isl2)
				var st := str(isl2.get("status", "locked"))
				var rcol := Color(0.90, 0.78, 0.44, 0.70) if st == "available" else Color(0.62, 0.68, 0.74, 0.35)
				_draw_dashed_route(cpos, ipos, rcol, i)
				if st == "available":
					_draw_arrow_head(cpos, ipos, rcol)

		for i in range(islands.size()):
			var isl3: Dictionary = islands[i]
			var p := get_island_display_pos(isl3)
			_draw_island(p, i, isl3, str(isl3.get("status", "locked")))

		_draw_info_cards()

		# Sprint 35B: 제목은 패널 상단 중앙 헤더(wm_title) 한 곳만 — 캔버스 좌상단 중복 제목 제거, 로드맵은 그 자리로
		if font != null:
			if roadmap_text != "":
				draw_string(font, Vector2(22.0, 32.0), roadmap_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.98, 0.84, 0.52, 0.95))
			draw_string(font, Vector2(w - 292.0, 32.0), "섬을 눌러 출항 · M 닫기", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.80, 0.86, 0.90, 0.85))

	func _draw_dashed_route(a: Vector2, b: Vector2, col: Color, seed_i: int) -> void:
		var dist := a.distance_to(b)
		if dist < 1.0:
			return
		var dir := (b - a) / dist
		var perp := Vector2(-dir.y, dir.x)
		var seg_len := 12.0
		var gap := 9.0
		var total := seg_len + gap
		var start_r := 70.0
		var end_r := dist - 70.0
		if end_r <= start_r:
			return
		var step := start_r
		var idx := 0
		while step < end_r:
			var s0 := maxf(start_r, step)
			var s1 := minf(end_r, step + seg_len)
			if s1 > s0:
				var wob := sin(anim_t * 1.8 + float(idx) * 0.6 + float(seed_i)) * 4.0
				var p0 := a + dir * s0 + perp * (wob + sin(float(idx) * 1.5) * 4.0)
				var p1 := a + dir * s1 + perp * (wob + sin(float(idx + 1) * 1.5) * 4.0)
				draw_line(p0, p1, col, 2.0)
			step += total
			idx += 1

	func _draw_arrow_head(a: Vector2, b: Vector2, col: Color) -> void:
		var dist := a.distance_to(b)
		if dist < 80.0:
			return
		var dir := (b - a) / dist
		var tip := b - dir * 70.0
		var perp := Vector2(-dir.y, dir.x)
		draw_colored_polygon(PackedVector2Array([tip, tip - dir * 14.0 + perp * 7.0, tip - dir * 14.0 - perp * 7.0]), col)

	func _draw_island(p: Vector2, idx: int, isl: Dictionary, status: String) -> void:
		var locked := status == "locked"
		var is_cur := status == "current"
		var base_col := Color(0.36, 0.52, 0.32)
		var edge_col := Color(0.78, 0.68, 0.40)
		var mtn_col := Color(0.24, 0.36, 0.26)
		if locked:
			base_col = Color(0.26, 0.32, 0.36)
			edge_col = Color(0.46, 0.50, 0.54)
			mtn_col = Color(0.18, 0.24, 0.28)
		elif status == "available":
			base_col = Color(0.34, 0.60, 0.34)
			edge_col = Color(1.0, 0.86, 0.42)
		var pts := PackedVector2Array()
		var n := 18
		for k in range(n):
			var a := TAU * float(k) / float(n)
			var r := 54.0 + sin(a * 3.0 + float(idx) * 1.3) * 8.0 + cos(a * 5.0 + float(idx)) * 5.0
			pts.append(p + Vector2(cos(a) * r * 1.22, sin(a) * r * 0.86))
		draw_colored_polygon(pts, base_col)
		var rim := PackedVector2Array()
		for k in range(pts.size()):
			rim.append(p + (pts[k] - p) * 0.78)
		draw_colored_polygon(rim, base_col.lightened(0.10) if not locked else base_col.darkened(0.05))
		var out := pts.duplicate()
		out.append(pts[0])
		draw_polyline(out, edge_col, 2.5 if is_cur else 1.8)
		draw_colored_polygon(PackedVector2Array([p + Vector2(-26.0, 6.0), p + Vector2(-10.0, -22.0), p + Vector2(6.0, 6.0)]), mtn_col)
		draw_colored_polygon(PackedVector2Array([p + Vector2(-4.0, 8.0), p + Vector2(14.0, -28.0), p + Vector2(32.0, 8.0)]), mtn_col.lightened(0.08))
		draw_rect(Rect2(p.x - 20.0, p.y + 6.0, 10.0, 7.0), Color(0.56, 0.30, 0.24) if not locked else Color(0.30, 0.30, 0.32))
		draw_rect(Rect2(p.x + 12.0, p.y + 8.0, 9.0, 6.0), Color(0.56, 0.30, 0.24) if not locked else Color(0.30, 0.30, 0.32))
		if is_cur:
			var pulse := 0.5 + 0.5 * sin(anim_t * 3.0)
			draw_arc(p, 74.0 + pulse * 4.0, 0.0, TAU, 36, Color(1.0, 0.86, 0.42, 0.75), 3.0)
			draw_arc(p, 82.0 + pulse * 5.0, 0.0, TAU, 36, Color(1.0, 0.86, 0.42, 0.25), 2.0)
			var sp := p + Vector2(62.0, 40.0 + sin(anim_t * 2.0) * 2.0)
			draw_colored_polygon(PackedVector2Array([sp + Vector2(-16.0, 0.0), sp + Vector2(16.0, 0.0), sp + Vector2(11.0, 8.0), sp + Vector2(-11.0, 8.0)]), Color(0.52, 0.34, 0.18))
			draw_rect(Rect2(sp.x - 1.0, sp.y - 22.0, 2.0, 22.0), Color(0.34, 0.24, 0.14))
			draw_colored_polygon(PackedVector2Array([sp + Vector2(1.0, -21.0), sp + Vector2(15.0, -12.0), sp + Vector2(1.0, -4.0)]), Color(0.94, 0.90, 0.78))
		if locked:
			draw_rect(Rect2(p.x - 8.0, p.y + 24.0, 16.0, 12.0), Color(0.60, 0.62, 0.66))
			draw_arc(Vector2(p.x, p.y + 24.0), 6.0, PI, TAU, 10, Color(0.60, 0.62, 0.66), 2.5)
		if font != null:
			var stg_lbl := str(isl.get("stage_label", ""))
			var title := ("%s %s" % [stg_lbl, str(isl.get("name", ""))]) if stg_lbl != "" else ("제%d섬 %s" % [int(isl.get("island_no", idx + 1)), str(isl.get("name", ""))])
			var ts := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 19)
			draw_string(font, p + Vector2(-ts.x * 0.5, 80.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, Color(1.0, 0.94, 0.78) if not locked else Color(0.68, 0.72, 0.78))
			var sub := str(isl.get("status_label", ""))
			var ss := font.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
			var badge_col := Color(0.96, 0.84, 0.46)
			if status == "current":
				badge_col = Color(1.0, 0.92, 0.62)
			elif status == "available":
				badge_col = Color(0.62, 0.96, 0.66)
			elif status == "locked":
				badge_col = Color(0.64, 0.68, 0.74)
			elif status == "need_ship" or status == "need_clear":
				badge_col = Color(0.98, 0.72, 0.46)
			draw_string(font, p + Vector2(-ss.x * 0.5, 101.0), sub, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, badge_col)

## Sprint 24: 엽전 주머니 UI 캔버스 (킹덤 투 크라운스 참고 — 오른쪽 그래픽 주머니 + 동전 입출 애니메이션)
## Sprint 36A: 스토리·이벤트 텍스트 패널 양끝 등불 장식 (디자인 가이드 v4 — 패널 #14101F 72% + 양끝 등불 #FFC46B)
class PanelLanternDecor extends Control:
	const GOLD := Color("#FFC46B")
	const GOLD_DIM := Color(0.36, 0.26, 0.16)
	var boxes: Array = []   # 비어 있으면 이 컨트롤의 size 기준 양끝, 있으면 각 Rect2의 양끝

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_boxes(b: Array) -> void:
		boxes = b
		queue_redraw()

	func _draw() -> void:
		if boxes.is_empty():
			_draw_at(Vector2(20.0, size.y * 0.5))
			_draw_at(Vector2(size.x - 20.0, size.y * 0.5))
		else:
			for r in boxes:
				var rr: Rect2 = r
				_draw_at(Vector2(rr.position.x + 19.0, rr.position.y + rr.size.y * 0.5))
				_draw_at(Vector2(rr.position.x + rr.size.x - 19.0, rr.position.y + rr.size.y * 0.5))

	func _draw_at(p: Vector2) -> void:
		# 금빛 등불: 후광 · 꼭지 줄 · 붉은 갓 · 금빛 각 · 아래 술
		draw_circle(p, 12.0, Color(GOLD.r, GOLD.g, GOLD.b, 0.18))
		draw_line(p + Vector2(0.0, -14.0), p + Vector2(0.0, -8.0), GOLD_DIM, 1.5)
		draw_rect(Rect2(p.x - 5.0, p.y - 8.0, 10.0, 14.0), GOLD.darkened(0.32))
		draw_rect(Rect2(p.x - 3.0, p.y - 6.0, 6.0, 10.0), GOLD)
		draw_rect(Rect2(p.x - 6.0, p.y - 10.0, 12.0, 2.5), GOLD_DIM)
		draw_line(p + Vector2(0.0, 6.0), p + Vector2(0.0, 12.0), GOLD, 1.5)


class CoinPouchCanvas extends Control:
	var main_node: Variant = null
	var font: Font
	var alpha_ui: float = 1.0
	var slide: float = 0.0
	var reason: String = ""

	func _draw() -> void:
		if main_node == null:
			return
		var w := size.x
		var h := size.y
		if w <= 0.0 or h <= 0.0:
			return
		var cfg: Dictionary = main_node.balance.data.get("pouch_ui", {}) if main_node.balance.data.get("pouch_ui", {}) is Dictionary else {}
		var slide_px := float(cfg.get("slide_px", 46.0))
		var ox := float(slide) * slide_px
		var a := clampf(alpha_ui, 0.0, 1.0)
		# 패널 배경 + 금테
		draw_rect(Rect2(ox + 2.0, 4.0, w - 4.0, h - 8.0), Color(0.08, 0.07, 0.05, 0.90 * a))
		draw_rect(Rect2(ox + 2.0, 4.0, w - 4.0, h - 8.0), Color(0.95, 0.78, 0.28, 0.85 * a), false, 2.5)
		draw_rect(Rect2(ox + 7.0, 9.0, w - 14.0, h - 18.0), Color(0.95, 0.78, 0.28, 0.25 * a), false, 1.0)
		# 제목
		var title := "엽전 주머니"
		var title_col := Color(1.0, 0.92, 0.66, a)
		if reason == "drop":
			title = "엽전 떨어뜨리는 중"
			title_col = Color(1.0, 0.84, 0.46, a)
		elif reason == "gain":
			title = "엽전 들어옴"
			title_col = Color(0.98, 0.94, 0.62, a)
		elif reason == "spend":
			title = "엽전 나감"
			title_col = Color(1.0, 0.78, 0.58, a)
		if font != null:
			draw_string(font, Vector2(ox + 14.0, 28.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, title_col)
		# 주머니 그래픽 (베 짠 자루 + 조임끈 + 엽전 문양)
		var cx := ox + w * 0.5
		var py := 90.0
		var full: bool = bool(main_node.is_pouch_full())
		var body_col := Color(0.64, 0.46, 0.26, a) if not full else Color(0.72, 0.38, 0.26, a)
		var body_dark := Color(0.44, 0.30, 0.16, a)
		var body_light := Color(0.80, 0.62, 0.38, a)
		var bob := sin(main_node.anim_time * 3.0) * 1.5
		draw_colored_polygon(PackedVector2Array([
			Vector2(cx - 26.0, py - 26.0 + bob), Vector2(cx + 26.0, py - 26.0 + bob),
			Vector2(cx + 46.0, py + 14.0 + bob), Vector2(cx + 38.0, py + 46.0 + bob),
			Vector2(cx, py + 56.0 + bob), Vector2(cx - 38.0, py + 46.0 + bob), Vector2(cx - 46.0, py + 14.0 + bob),
		]), body_col)
		draw_colored_polygon(PackedVector2Array([
			Vector2(cx - 46.0, py + 14.0 + bob), Vector2(cx - 34.0, py + 30.0 + bob), Vector2(cx - 24.0, py + 12.0 + bob), Vector2(cx - 30.0, py - 12.0 + bob),
		]), body_dark)
		draw_colored_polygon(PackedVector2Array([
			Vector2(cx + 30.0, py - 20.0 + bob), Vector2(cx + 44.0, py + 6.0 + bob), Vector2(cx + 30.0, py + 26.0 + bob), Vector2(cx + 24.0, py - 6.0 + bob),
		]), body_light)
		# 주둥이 + 조임끈
		draw_colored_polygon(PackedVector2Array([
			Vector2(cx - 22.0, py - 26.0 + bob), Vector2(cx - 16.0, py - 44.0 + bob), Vector2(cx + 16.0, py - 44.0 + bob), Vector2(cx + 22.0, py - 26.0 + bob),
		]), body_dark)
		draw_rect(Rect2(cx - 28.0, py - 30.0 + bob, 56.0, 6.0), Color(0.92, 0.76, 0.34, a))
		draw_rect(Rect2(cx - 4.0, py - 42.0 + bob, 8.0, 8.0), Color(0.96, 0.82, 0.40, a))
		# 엽전 문양 (가운데)
		draw_circle(Vector2(cx, py + 12.0 + bob), 15.0, Color(0.55, 0.36, 0.08, a))
		draw_circle(Vector2(cx, py + 12.0 + bob), 12.5, Color(0.96, 0.78, 0.22, a))
		draw_rect(Rect2(cx - 4.0, py + 8.0 + bob, 8.0, 8.0), Color(0.22, 0.16, 0.10, a))
		# 보유 엽전 큰 숫자
		var coins: int = int(main_node.king_coins)
		if font != null:
			draw_string(font, Vector2(ox + w * 0.5 - 34.0, 178.0), "x %d" % coins, HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Color(1.0, 0.90, 0.36, a))
		# 주머니 칸 막대 (사용/최대)
		var used: int = int(main_node.get_pouch_used())
		var mx: int = int(main_node.get_pouch_max())
		var free_slots: int = int(main_node.get_pouch_free())
		var bar_x := ox + 16.0
		var bar_y := 192.0
		var bar_w := w - 32.0
		draw_rect(Rect2(bar_x, bar_y, bar_w, 14.0), Color(0.16, 0.13, 0.08, 0.95 * a))
		var ratio := clampf(float(used) / maxf(1.0, float(mx)), 0.0, 1.0)
		var fill_col := Color(1.0, 0.36, 0.32, a) if full else Color(0.95, 0.80, 0.32, a)
		draw_rect(Rect2(bar_x, bar_y, bar_w * ratio, 14.0), fill_col)
		draw_rect(Rect2(bar_x, bar_y, bar_w, 14.0), Color(0.95, 0.78, 0.28, 0.55 * a), false, 1.0)
		if font != null:
			draw_string(font, Vector2(bar_x, bar_y + 33.0), "주머니 %d/%d · 남은 자리 %d" % [used, mx, free_slots], HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.94, 0.88, 0.66, a))
			if reason == "drop":
				draw_string(font, Vector2(bar_x, bar_y + 54.0), "떨어뜨린 엽전 %d닢 · 남은 주머니 %d/%d" % [int(main_node.drop_gesture_total), free_slots, mx], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.84, 0.46, a))
		# 동전 입출 애니메이션
		var fx_list: Array = main_node.pouch_coin_fx
		for fx in fx_list:
			var age := float(fx.get("age", 0.0))
			if age < 0.0:
				continue
			var life := maxf(0.05, float(fx.get("life", 0.42)))
			var prog := clampf(age / life, 0.0, 1.0)
			var dir := str(fx.get("dir", "in"))
			var seed_v := float(fx.get("seed", 0.0))
			var cpos := Vector2(cx, py + 10.0)
			if dir == "in":
				var start_p := Vector2(w + 10.0 + seed_v * 10.0, h * 0.35 + seed_v * 14.0)
				cpos = start_p.lerp(Vector2(cx, py + 10.0), prog)
				cpos.y -= sin(prog * PI) * 34.0
			elif dir == "out":
				var end_p := Vector2(-16.0 - seed_v * 12.0, h * 0.42 + seed_v * 10.0)
				cpos = Vector2(cx, py + 10.0).lerp(end_p, prog)
				cpos.y -= sin(prog * PI) * 30.0
			else:
				cpos = Vector2(cx - 10.0 + seed_v * 20.0, py + 46.0 + prog * prog * 96.0 + prog * 16.0)
			var ca := (1.0 - prog) * 0.95 * a if dir != "drop" else (1.0 - prog * 0.4) * a
			var cr := 9.0 - prog * 2.0 if dir != "drop" else 8.0
			draw_circle(cpos, cr, Color(0.55, 0.36, 0.08, ca))
			draw_circle(cpos, cr - 1.6, Color(0.98, 0.80, 0.24, ca))
			draw_rect(Rect2(cpos.x - 2.0, cpos.y - 2.0, 4.0, 4.0), Color(0.22, 0.16, 0.10, ca))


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
var base_world_min_x := -81250.0
var base_world_max_x := 81250.0

# Cycle state
var day := 1
var phase: Phase = Phase.DAY
var phase_timer := 0.0
var day_duration := 140.0
var dusk_warning_sec := 15.0
var night_duration := 70.0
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
var royal_seal_age := 0.0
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
# Sprint 17: 2단계 귀문(1차 작은 귀문 → 2차 큰 귀문) · 넓어진 맵 탐험 이벤트
var small_gates: Array[Dictionary] = []
var exploration_events: Array[Dictionary] = []
var squad_target_small_side := 0
var gate_spawn_toggle: Dictionary = {-1: 0, 1: 0}
var campfire_wildlife_timer := 0.0
var current_mount := "horse"
var mount_stamina := 100.0
var mount_max_stamina := 100.0
var mount_stable_x := -150.0
var haetae_unlocked := false
var counter_wave_triggered_count := 0
var squad_order_active := false
var squad_target_portal_idx := 1
# Sprint 33 (seq 200): 귀문 공략 AI — 무관 집결 이동·도깨비 우선 교전·궁병 후열 동행
var gate_march_valid := false
var gate_march_key := ""
var gate_march_alive_key := ""
var gate_march_front_d := 0.0
var gate_march_stage := "march"
var _gate_plan: Dictionary = {}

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
var camp_spawn_toggle := 0
var wildlife_respawn_timer := 0.0
var campfire_wildlife_cfg: Dictionary = {}
var cycle_index_campfire := 0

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
var bgm_players: Array[AudioStreamPlayer] = []
var bgm_active := 0
var bgm_fade_t := 1.0
var bgm_fade_duration := 3.0
var bgm_fading := false
var bgm_gains: Array[float] = [1.0, 0.0]
var bgm_prev := ""
var sfx_players: Array[AudioStreamPlayer] = []
var sfx_next_player := 0
var audio_unlocked := false
var audio_built := false
var sfx_play_count := 0
var bgm_current := ""
var cheongryong_unlocked := false
const AUDIO_RATE := 16000
# ---------------- Sprint 34A: 해질녘 귀가 · 시간 신호 소리 (절차적 합성) ----------------
var rooster_crowed_tonight := false
var rooster_play_count := 0
var owl_schedule_active := false
var owl_timer := 0.0
var owl_active := false
var owl_elapsed := 0.0
var owl_env := 0.0
var owl_play_count := 0
var owl_last_gap := 0.0
var owl_player: AudioStreamPlayer
var time_signal_clock := 0.0
var time_signal_events: Array = []

# Sprint 13: 광활한 섬, 물/날씨, 조선소, 월드맵, 횃불, 보부상 안내, 디버그
var world_map_open := false
var cleared_regions: Array = []
var post_victory_explore := false
var shipyard: Dictionary = {}
var landmarks: Array[Dictionary] = []
var signposts: Array[Dictionary] = []
var signpost_cooldown := 0.0
var signpost_radius := 90.0
var mount_stamina_bonus := 0
var haetae_discovered := false
var cheongryong_discovered := false
var _mount_sites_runtime: Array[Dictionary] = []
# ---------------- Sprint 33 (디자인 v2 1단계): 미리 구운 배경 텍스처 레이어 ----------------
const BG_V2_DIR := "res://assets/bg/"
const BG_V2_FILES := {
	"sky": "bg_sky.png",
	"sky_day": "bg_sky_day.png",
	"moon": "bg_moon.png",
	"sun": "bg_sun.png",
	"mtn_far": "bg_mtn_far.png",
	"mtn_near": "bg_mtn_near.png",
	"pine_mid": "bg_pine_mid.png",
	"pine_frame_l": "bg_pine_frame_l.png",
	"pine_frame_r": "bg_pine_frame_r.png",
	"ground": "bg_ground.png",
	"water": "bg_water.png",
	"reflect": "bg_reflect.png",
	"reeds_l": "bg_reeds_l.png",
	"reeds_r": "bg_reeds_r.png",
	"reeds_fringe": "bg_reeds_fringe.png",
}
# 패럴랙스 속도 (작을수록 먼 층) — 하늘 0.03 < 먼 산 0.10 < 앞 산 0.22 < 소나무숲 0.45 < 지면·물 1.0 < 전경 갈대 풀띠 1.15
const BG_V2_PARALLAX := {
	"sky": 0.03, "mtn_far": 0.10, "mtn_near": 0.22, "pine_mid": 0.45,
	"ground": 1.0, "water": 1.0, "reflect": 1.0, "reeds_fringe": 1.15,
}
# 레이어 세로 배치 (월드 y, 텍스처 픽셀 = 논리 픽셀 1:1)
const BG_V2_LAYOUT := {
	"sky_top": -160.0,
	"mtn_far_top": 170.0, "mtn_far_bottom": 590.0,
	"mtn_near_top": 230.0, "mtn_near_bottom": 560.0,
	"pine_mid_top": 218.0, "pine_mid_bottom": 552.0,
	"ground_top": 528.0, "ground_bottom": 660.0,
	"water_top": 628.0, "water_bottom": 860.0,
}
const BG_V2_CELESTIAL := {"moon": Vector2(230.0, 110.0), "sun": Vector2(210.0, 118.0)}
const BG_V2_FRAME_OFFSET := Vector2(8.0, 12.0)
const BG_V2_REEDS_INSET := 12.0

# ---------------- Sprint 33 (디자인 v2 가독성 패스): 캐릭터·오브제 가독성 ----------------
# 표시 크기(충돌·좌표는 그대로, 시각 스케일만 — 상단 이름표는 같은 배율로 위치 보정)
const READ_CHAR_SCALE := 1.20          # 백성·방랑자·활잡이·목수·농민·무관 (기준 100% → 120%)
const READ_DOKKAEBI_SCALE := 1.18      # 도깨비 (뿔·방망이 실루엣)
const READ_PRINCE_SCALE := 1.15        # 세자·탈것
const READ_GENERAL_SCALE := 1.15       # 장군
# 림라이트(낮 따뜻한 빛 / 밤 달빛 청백) · 접지 그림자
# Sprint 34 Fix: 캐릭터 뒤 순검정 사각형 외곽선 박스(_draw_char_outline_box/span)는 제거 — READ_OUTLINE_COL은 활·창·깃발의 얇은 밑선에만 남는다
const READ_OUTLINE_COL := Color(0.045, 0.04, 0.065, 0.94)
const READ_DETAIL_OUTLINE_PX := 1.1
# ---- Sprint 36A: 1px 금빛 림라이트 (v4 — 낮/등불 광원 쪽 금빛 #FFC46B) ----
const READ_RIM_DAY := Color(1.0, 0.7686, 0.4196, 0.92)   # = #FFC46B (디자인 토큰 금빛)
const READ_RIM_NIGHT := Color(0.70, 0.84, 1.0, 0.95)
const READ_RIM_DUSK := Color(1.0, 0.80, 0.62, 0.90)
const READ_RIM_DAWN := Color(1.0, 0.86, 0.80, 0.88)
const READ_SHADOW_DAY := Color(0.05, 0.04, 0.05, 0.34)
const READ_SHADOW_NIGHT := Color(0.02, 0.02, 0.04, 0.48)
const READ_SHADOW_DUSK := Color(0.05, 0.03, 0.05, 0.40)
# 밤 최소 밝기 보장 (캐릭터 루마 하한 + 쿨톤 달빛 보정)
const READ_NIGHT_MIN_LUMA := 0.34
# 중경 소나무숲 앞 옅은 안개 띠 (밤은 달빛에 맞춘 푸른 안개)
const READ_PINE_FOG_DAY := Color(0.84, 0.91, 0.96, 0.20)
const READ_PINE_FOG_NIGHT := Color(0.26, 0.35, 0.56, 0.22)
const READ_PINE_FOG_DUSK := Color(0.80, 0.62, 0.68, 0.18)
const READ_PINE_FOG_DAWN := Color(0.88, 0.82, 0.94, 0.18)
const READ_PINE_FOG_TOP := 372.0        # 안개 띠 시작(y) — 소나무숲 아래쪽 허리~지면
const READ_PINE_FOG_BOTTOM := 536.0
# 밤 물 반사 줄기 (달빛 청백 · 등불 금빛)
const READ_WATER_STREAK_MOON := Color(0.80, 0.89, 1.0, 0.52)
const READ_WATER_STREAK_LAMP := Color(1.0, 0.78, 0.42, 0.52)
const READ_WATER_STREAK_REACH := 130.0
# 밤 등불 광원 풀 (지면에 떨어지는 따뜻한 빛 풀)
const READ_NIGHT_POOL_COL := Color(1.0, 0.72, 0.36, 0.13)
const READ_NIGHT_POOL_RADIUS := 120.0
# 가까이 갔을 때의 가벼운 상호작용 펄스 반경
const READ_INTERACT_PULSE_RADIUS := 210.0
# 역할 색상 블록(명도 차이 확대 — 테스트·보고 대표색)
const READ_ROLE_COLORS := {
	"prince_robe": Color(0.14, 0.30, 0.66), "prince_crown_gold": Color(1.0, 0.86, 0.34),
	"peasant_white": Color(0.98, 0.97, 0.92), "vagrant_white": Color(0.90, 0.88, 0.82),
	"archer_green": Color(0.22, 0.64, 0.36), "archer_gat": Color(0.12, 0.13, 0.16),
	"officer_red": Color(0.68, 0.16, 0.18), "officer_armor_hi": Color(0.88, 0.30, 0.26),
	"general_teal": Color(0.14, 0.56, 0.66), "general_red": Color(0.86, 0.24, 0.20),
	"dokkaebi_eye": Color(0.86, 0.56, 1.0),
}
# ---------------- Sprint 34: 뮤즈 캐릭터 시트 v1 (docs/design-references/character-sheet-v1.webp) 누끼 아틀라스 ----------------
const CHAR_SHEET_DIR := "res://assets/chars_v1_sheet/"
const CHAR_SHEET_ATLAS_FILE := "chars_sheet_v1_atlas.png"
const CHAR_SHEET_META_PATH := "res://data/chars_sheet_v1.json"
const CHAR_SHEET_NAMES := ["prince", "peasant", "farmer", "builder", "archer", "officer", "general", "dokkaebi"]
# ---------------- Sprint 34D: 소수정 3종 (세자 기마 접촉선 · 도깨비 무기 실루엣/보라 눈 발광 · 활잡이 이름표 겹침) ----------------
const PRINCE_SADDLE_TOP_OFFSET := 30.0    # _draw_mount_sprite 안장 윗선 = gy - 30 (기존 값 그대로)
const PRINCE_RIDER_BASE_OFFSET := 28.0    # Sprint 34D: 세자 발밑 기준선 — 기존 gy - 9 → gy - 28 (19px 상향, 안장 윗선에 2px 겹쳐 앉음)
const PRINCE_TORCH_RIDER_OFFSET_Y := -7.0 # 올라간 세자 손 높이에 맞춘 시트 기마 횃불 y 보정(공용 함수 값은 그대로)
const DOKKAEBI_SHEET_HAND_FRONT := Vector2(50.0, 62.0)   # 원화 도깨비 앞손(스프라이트 픽셀 · 56x102)
const DOKKAEBI_SHEET_HAND_BACK := Vector2(8.0, 79.0)     # 원화 도깨비 뒷손(스프라이트 픽셀)
const DOKKAEBI_SHEET_EYES := [Vector2(45.5, 20.5), Vector2(49.5, 21.5)]  # 원화 도깨비 두 눈(스프라이트 픽셀)
var char_sheet_tex: Texture2D = null
var char_sheet_sprites: Dictionary = {}
var char_sheet_loaded := false
var bg_v2_tex: Dictionary = {}
var bg_v2_loaded := false
var bg_v2_frame_draws := 0   # 이번 프레임에 v2 배경이 그린 텍스처 사각형 수(성능 가드·테스트용)
# ---------------- Sprint 34A: 배경 자산 지연 로딩 + 캐시 + 섬 이동 진행률 ----------------
# 시작 섬(1섬 유배도) 첫 화면에 당장 필요한 코어 자산만 먼저 읽고, 밤 전용 하늘·달 등 비핵심 자산은
# 필요해지는 순간에 지연 로드한다. 한 번 읽은 텍스처는 bg_v2_tex에 캐시되어 재방문 시 재로드하지 않는다.
const BG_V2_CORE_KEYS := ["sky_day", "sun", "mtn_far", "mtn_near", "pine_mid", "pine_frame_l", "pine_frame_r", "ground", "water", "reflect", "reeds_l", "reeds_r", "reeds_fringe"]
const BG_V2_LAZY_KEYS := ["sky", "moon"]
var bg_v2_lazy_pending: Array = []
var bg_v2_lazy_loads := 0
var bg_v2_lazy_hits := 0
var bg_v2_region_cache: Dictionary = {}
var bg_v2_region_loaded: Dictionary = {}
var island_load_timer := 0.0
var island_load_progress := 1.0
var island_load_last_region := -1
var bg_load_overlay_draws := 0
# Sprint 34A: 해질녘 귀가 모드 — DUSK_WARNING 진입 시 켜져서 DAY가 시작될 때 꺼진다 (밤새 유지)
var dusk_homing_today := false
# Sprint 33 (가독성 패스): 이번 프레임 가독성 드로잉 계측 + 캐릭터 배율 변환 상태
var read_frame_stats: Dictionary = {"shadow": 0, "outline": 0, "rim": 0, "sparkle": 0, "pulse": 0, "pool": 0, "streak": 0, "tf_leaked": 0}
# Sprint 34D: 이번 프레임에 실제로 그린 이름표(라벨·rect) — 활잡이 21px 대열 겹침 검증·중복 숨김용
var read_frame_nameplates: Array = []
var read_frame_nameplate_rects: Array[Rect2] = []
var read_frame_np_flat: PackedFloat32Array = PackedFloat32Array()
var _char_tf_on := false
var _char_tf_ox := 0.0
var _char_tf_oy := 0.0
var _char_tf_s := 1.0
var debug_lineup_freeze := false   # 디버그 가독성 라인업: 유닛 이동 정지(개발자 모드 전용)

var water_y := 628.0
var water_time := 0.0
var water_ripples: Array[Dictionary] = []
var weather_today := "clear"
var rain_intensity := 0.0
var rain_timer := 0.0
var rain_ripple_timer := 0.0
var weather_forced := ""
var move_hold_time := 0.0
var gallop_ramp_sec := 0.9
var gallop_mult := 1.28
var world_map_overlay: Control
var world_map_canvas: WorldMapCanvas
var world_map_title_label: Label
var world_map_summary_label: Label
# Sprint 35: 이야기 조각 도감 + 섬 진입 안내
var btn_codex: Button
var story_codex_open := false
var story_codex_overlay: Control
var story_codex_list: GridContainer
var story_codex_progress_label: Label
var story_codex_close_btn: Button
var story_codex_entry_texts: Array = []
var story_codex_refresh_count := 0
var island_entry_panel: Panel
var island_entry_title_label: Label
var island_entry_detail_label: Label
var island_entry_timer := 0.0
var island_entry_notice_region := -1
var island_entry_notice_text := ""
var nearby_panel: Panel
var nearby_label: Label
var explore_label: Label
var btn_worldmap: Button
var btn_continue_explore: Button
var sailing_anim_timer := 0.0
var sailing_anim_from := 0
var sailing_anim_to := 0
var debug_mode := false

# ---------------- Sprint 14: 긴장감 · 분산 배치 · 탐험 동반자 · 생동감 ----------------
var tonight_wave_plan: Array[Dictionary] = []
var wave_spawn_index := 0
var retaliation_timer := 0.0
var retaliation_side := 0
var retreat_warning_timer := 0.0
var emergency_wall_idx := -1
var tools_stolen := 0
var bribes_used := 0
var dokkaebis_bribed := 0
var thief_warned_tonight := false
var flyer_warned_tonight := false
var thief_spawned_tonight := 0
var brute_summon_warned := false
var hunting_grounds: Array[Dictionary] = []
var outposts: Array[Dictionary] = []
var companion_site: Dictionary = {}
var has_sapsal := false
var companion_discovered := false
var fish_jumps: Array[Dictionary] = []
var fish_jump_timer := 3.0
var blood_moon_eve_announced := false
var sapsal_bark_timer := 0.0
var counter_wave_banner_shown := false
# ---------------- Sprint 14 보강(seq 80): 숲·기력 지점·밤 노출·목수 작업 ----------------
var forests: Array[Dictionary] = []
# ---------------- Sprint 16 (seq 88): 전 구간 분산 나무 + 나무별 자연 방벽 감속 ----------------
var trees: Array[Dictionary] = []
var tree_cfg: Dictionary = {}
# ---------------- Sprint 30: 성능 캐시 (개체 수가 많을 때 매 프레임 반복 순회를 줄인다) ----------------
var _tree_slow_idx_dirty := true
var _tree_slow_idx_count := -1
var _tree_slow_idx_x := PackedFloat32Array()
var _tree_slow_idx_r := PackedFloat32Array()
var _tree_slow_idx_m := PackedFloat32Array()
var _tree_slow_idx_max_r := 0.0
var _jangseung_cache_dirty := true
var _jangseung_cache: Array = []
var _variant_cfg_cache: Dictionary = {}
var _variant_cfg_cache_valid := false
var _officer_unit_indices: Array[int] = []
var _hunt_range_tick := -1
var _hunt_range_value := 650.0
var _unit_frame_tick := 0
var _dok_pos_x := PackedFloat32Array()
var _dok_pos_fly := PackedByteArray()
var _dok_pos_active := false
var _dok_pos_dirty := true
var _dok_pos_count := 0
var _dash_unit_x := PackedFloat32Array()
var _dash_unit_idx := PackedInt32Array()
var _dash_unit_dirty := true
var _view_l_f := -1000000.0
var _view_r_f := 1000000.0
var stamina_spots: Array[Dictionary] = []
var exposure_timer := 0.0
var exposure_spawns := 0
var exposure_warned := false
var peddler_departed := false

# --- Sprint 15: 자원 다원화(옥·석재 기술) · 확장 맵 POI · 개발자 모드 ---
# --- Sprint 18 (원작 리워크): 엽전=체력 · 물리 엽전 수집 · 비용 슬롯 · 건축 시간 · 돌진 · 아날로그 이동/기력 · 나무 터 ---
var coin_seq := 0
var total_delivered_coins := 0
var total_tree_coins := 0
var total_slot_paid := 0
var king_hit_count := 0
var cleared_lots: Array[Dictionary] = []
var merchant: Dictionary = {}
var slot_fly_fx: Array[Dictionary] = []
var slot_burst_fx: Array[Dictionary] = []
var speed_tier := 0
var speed_tier_override := -1
var pointer_press_origin := Vector2.ZERO
var pointer_drag_dist := 0.0
var stamina_tired := false
var cleared_wildlife_timer := 0.0
var has_quarry_tech := false
var quarry: Dictionary = {}
var hermit: Dictionary = {}
var hermit_unlocked := false
var stone_statues: Array[Dictionary] = []
var statue_guard := false
var statue_harvest := false
var jade_chests: Array[Dictionary] = []
var dropped_jades: Array[Dictionary] = []
var jade_stolen_total := 0
var jade_recovered_total := 0
var dev_mode_from_url := false
var btn_dev: Button
var jade_label: Label
var resource_label: Label
var debug_label: Label
var speed_label: Label
var stamina_bar: ProgressBar
var pouch_text_label: Label
# ---- Sprint 22: 어보 탈취 연출·추격 / 마을 붕괴 / 직업 HUD / 캠페인 / 승선 명단 ----
var seal_alert_timer := 0.0
var seal_slowmo_timer := 0.0
var seal_slowmo_scale := 0.3
var seal_carrier_x := 0.0
var seal_stolen_time := 0.0
var game_over_kind := ""
var float_texts: Array[Dictionary] = []
var job_loss_flash_timer := 0.0
var tools_lost_events := 0
var vagrant_demote_events := 0
var village_collapse_timer := 0.0
var village_collapse_triggered := false
var hangang_route_passed := false
var job_hud_label: Label
var seal_alert_label: Label
var stage_hud_label: Label
var roadmap_label: Label
var boarding_label: Label
var title_intro_label: Label
# ---- Sprint 23: 거대 도깨비 등장 시각 · 밤 보상 풀 · 섬 차별화 · 궁장 합류 · 히든피스 실효 · 탈것 5종 · 엽전 드롭 제스처 ----
var night_reward_pool := 0
var brute_spawn_queue: Array[Dictionary] = []
var brute_spawn_index := 0
var general_present := true
var general_joined := true
var general_join_event_active := false
var general_join_enemies := 0
var general_join_announced := false
var general_join_x := 5800.0
var general_join_radius := 230.0
# Sprint 31 (36번): 장군 조우 연출 — 장군을 처음 마주친 순간(found)·합류 순간(joined)에 1.6초 금빛 강조
var general_encounter_fx := 0.0
var general_encounter_total := 0.0
var general_encounter_kind := ""
var general_encounter_x := 0.0
var hidden_pieces: Array[Dictionary] = []
var region_landmark: Dictionary = {}
var bull_unlocked := false
var bull_discovered := false
var noru_unlocked := false
var noru_discovered := false
var tiger_unlocked := false
var tiger_discovered := false
var mount_special_cd := 0.0
var mount_pouch_bonus := 0
var mount_special_use_count := 0
var seal_track_timer := 0.0
var jangseung_warn_cd := 0.0
var jangseung_warn_timer := 0.0
var jangseung_warn_text := ""
var drop_gesture_active := false
var drop_gesture_timer := 0.0
var drop_gesture_total := 0
var drop_gesture_linger := 0.0
var key_drop_held := false
var key_drop_timer := 0.0
var pointer_down_dy := 0.0
var pool_label: Label
var hidden_hud_label: Label
var drop_gesture_label: Label
var region_theme_label: Label
# Sprint 24: 9) 섬 고유 옥 획득처·이벤트 / 10) 인트로 / 12) 엽전 주머니 UI
var island_jade_site: Dictionary = {}
var island_events: Array[Dictionary] = []
var story_fragments: Array[String] = []
var explore_buff_timer := 0.0
var explore_buff_kind := ""
var intro_active := false
var intro_step_index := 0
var intro_step_timer := 0.0
var intro_time := 0.0
# Sprint 30 (32번): 인트로 장면 경과 시간(연출 타임라인)·자막 타이핑 상태
var intro_step_elapsed := 0.0
var intro_caption_shown := -1
var intro_caption_text := ""
var intro_completed := false
var intro_reward_granted := 0
var intro_title_label: Label
var intro_text_label: Label
var intro_hint_label: Label
var intro_dim: ColorRect
var btn_intro_skip: Button
# Sprint 31 (38번): 인트로 수동 넘기기 — [넘어가기]/[시작하기] 주 버튼 + 장면 전환 페이드
var btn_intro_next: Button
var intro_advance_timer := 0.0
var intro_advance_sec := 0.45
# ---- Sprint 36A: 인트로·스토리 하단 텍스트 1.5배 · 월페이퍼 구도(패널 확대에 맞춰 지면선 상향) ----
const INTRO_TEXT_SCALE := 1.5
const INTRO_TITLE_FONT_BASE := 22
const INTRO_BODY_FONT_BASE := 17
const INTRO_HINT_FONT_BASE := 14
const INTRO_NEXT_BTN_FONT_BASE := 22
const INTRO_SKIP_BTN_FONT_BASE := 15
const INTRO_TITLE_FONT := 33      # 22 × 1.5 (정확)
const INTRO_BODY_FONT := 26       # 17 × 1.5 = 25.5 → 정수 폰트 크기 반올림(올림) 26 (×1.529)
const INTRO_HINT_FONT := 21       # 14 × 1.5 (정확)
const INTRO_NEXT_BTN_FONT := 33   # 22 × 1.5 (정확)
const INTRO_SKIP_BTN_FONT := 23   # 15 × 1.5 = 22.5 → 정수 폰트 크기 반올림(올림) 23 (×1.533)
const INTRO_PANEL_X := 36.0
const INTRO_PANEL_W := 970.0
const INTRO_PANEL_H := 124.0    # 화면 720의 17.2% (디자인 가이드 v4: 패널 높이 ≤ 18% = 129px)
const INTRO_PANEL_BOTTOM_MARGIN := 10.0
const INTRO_GROUND_Y := 540.0   # 월페이퍼 지면선 유지 — 패널(상단 586)이 지면 아래만 덮는다
const INTRO_TEXT_COLOR := Color(0.98, 0.94, 0.86)
const INTRO_PANEL_ALPHA := 0.72
# ---- 디자인 가이드 v4 팔레트 토큰 (한 장면 한 색온도) ----
const TOKEN_HANJI_TOP := Color("#F2D8A7")
const TOKEN_HANJI_BOT := Color("#E8A56B")
const TOKEN_NIGHT_TOP := Color("#16213E")
const TOKEN_NIGHT_BOT := Color("#0B1026")
const TOKEN_GOLD := Color("#FFC46B")
const TOKEN_PURPLE := Color("#8B5CF6")
const TOKEN_PANEL_BG := Color("#14101F")
# ---- Sprint 36A: 게임 중 이벤트 메시지 1.5배 + 반투명 어두운 패널( v4: #14101F 72% + 양끝 등불) ----
const EVENT_BANNER_FONT_BASE := 22
const EVENT_NOTIFY_FONT_BASE := 19
const EVENT_BANNER_FONT := 33     # 22 × 1.5 (정확)
const EVENT_NOTIFY_FONT := 29     # 19 × 1.5 = 28.5 → 정수 폰트 크기 반올림(올림) 29 (×1.526)
const EVENT_PANEL_MAX_W := 940.0
const EVENT_PANEL_CENTER_X := 592.0
const EVENT_BANNER_PAD_X := 34.0
const EVENT_BANNER_PAD_Y := 12.0
const EVENT_NOTIFY_PAD_X := 32.0
const EVENT_NOTIFY_PAD_Y := 10.0
const EVENT_BANNER_LINE_SPACING := 8
const EVENT_NOTIFY_LINE_SPACING := 6
const EVENT_STACK_TOP := 180.0
const EVENT_PANEL_BG := Color(0.0784, 0.0627, 0.1216, 0.72)   # #14101F · alpha 0.72
const EVENT_PANEL_BORDER := Color(0.95, 0.78, 0.38, 0.95)
const EVENT_NOTIFY_BORDER := Color(0.78, 0.86, 0.96, 0.88)
const EVENT_PANEL_MAX_H := 129.0  # 화면 720의 18%
var banner_panel: Panel
var notify_panel: Panel
var event_decor: PanelLanternDecor
var intro_decor: PanelLanternDecor
var _event_stack_bottom := 180.0
var pouch_canvas: CoinPouchCanvas
var jade_panel: Panel
var hud_top_bg: ColorRect
var res_panel: Panel
var pouch_ui_timer := 0.0
var pouch_ui_alpha := 0.0
var pouch_ui_reason := ""
var pouch_ui_slide := 0.0
var pouch_ui_last_coins := 0
var pouch_coin_fx: Array[Dictionary] = []
var pouch_full_notice_cd := 0.0
# ---- Sprint 29 (29): 플레이 모드 텍스트 최소화 + 적시 알림 ----
var notify_label: Label
# (Sprint 36A) 배너·알림 패널: banner_panel · notify_panel — 위 const/var 블록에 선언
var play_notify_current: Dictionary = {}
var play_notify_clock := 0.0
var play_notify_last: Dictionary = {}
var play_notify_shown_total := 0
var _play_nameplate_count := 0


func _ready() -> void:
	_load_bg_v2_textures()
	_load_char_sheet()
	balance = BalanceScript.load_from_file()
	_apply_balance()
	_init_dev_mode_from_url()
	_init_world()
	if is_headless_test:
		game_started = true
	else:
		game_started = false
		_setup_camera_and_hud()
		_setup_overlays()
		_show_title_overlay()


func _apply_balance() -> void:
	base_world_min_x = float(balance.get_value("world", "min_x", -81250.0))
	base_world_max_x = float(balance.get_value("world", "max_x", 81250.0))
	world_min_x = base_world_min_x
	world_max_x = base_world_max_x
	ground_y = float(balance.get_value("world", "ground_y", ground_y))
	left_portal_x = float(balance.get_value("world", "left_portal_x", left_portal_x))
	right_portal_x = float(balance.get_value("world", "right_portal_x", right_portal_x))
	king_speed = float(balance.get_value("king", "speed", king_speed))
	king_coins = int(balance.get_value("king", "start_coins", king_coins))
	king_max_coins = int(balance.get_value("king", "max_coins", king_max_coins))
	# Sprint 18: 피격 무적 시간 없음 (원작과 동일 — 같은 도깨비의 공격 쿨다운으로만 제한)
	day_duration = float(balance.get_value("cycle", "day_duration_sec", day_duration))
	dusk_warning_sec = float(balance.get_value("cycle", "dusk_warning_sec", dusk_warning_sec))
	night_duration = float(balance.get_value("cycle", "night_duration_sec", night_duration))
	dawn_summary_sec = float(balance.get_value("cycle", "dawn_summary_sec", dawn_summary_sec))
	water_y = ground_y + float(balance.get_value("water", "y_offset", 88.0))
	gallop_ramp_sec = float(balance.get_value("movement", "gallop_ramp_sec", 0.9))
	gallop_mult = float(balance.get_value("movement", "gallop_mult", 1.28))
	signpost_radius = float(balance.get_value("movement", "signpost_radius", 90.0))
	bgm_fade_duration = float(balance.get_value("audio", "bgm_crossfade_sec", 3.0))
	intro_advance_sec = float(balance.get_value("intro_flow", "advance_fade_sec", 0.45))
	_variant_cfg_cache_valid = false


func _init_world(region_index: int = -1, keep_voyage_progress: bool = false) -> void:
	debug_lineup_freeze = false
	var kept_ship_stage := 0
	var kept_ship_coins := 0
	var kept_cleared: Array = []
	var kept_haetae_disc := false
	var kept_haetae_unl := false
	var kept_cheong_disc := false
	var kept_cheong_unl := false
	var kept_stamina_bonus := 0
	var kept_hermit := false
	var kept_sapsal := false
	var kept_companion_disc := false
	var kept_bull_disc := false
	var kept_bull_unl := false
	var kept_noru_disc := false
	var kept_noru_unl := false
	var kept_tiger_disc := false
	var kept_tiger_unl := false
	var kept_general_joined := general_joined
	if keep_voyage_progress:
		# Sprint 22: 배 승선 시 은둔자 장수·삽살개는 동행한다
		kept_hermit = hermit_unlocked
		kept_sapsal = has_sapsal
		kept_companion_disc = companion_discovered
	if keep_voyage_progress and not shipyard.is_empty():
		kept_ship_stage = int(shipyard.get("stage", 0))
		kept_ship_coins = int(shipyard.get("coins", 0))
		kept_cleared = cleared_regions.duplicate()
		kept_haetae_disc = haetae_discovered
		kept_haetae_unl = haetae_unlocked
		kept_cheong_disc = cheongryong_discovered
		kept_cheong_unl = cheongryong_unlocked
		kept_stamina_bonus = mount_stamina_bonus
		kept_bull_disc = bull_discovered
		kept_bull_unl = bull_unlocked
		kept_noru_disc = noru_discovered
		kept_noru_unl = noru_unlocked
		kept_tiger_disc = tiger_discovered
		kept_tiger_unl = tiger_unlocked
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
	post_victory_explore = false
	world_map_open = false
	# Sprint 35: 도감·섬 진입 안내 상태 초기화
	story_codex_open = false
	if story_codex_overlay != null:
		story_codex_overlay.visible = false
	hide_island_entry_notice()
	# Sprint 24: 인트로·이야기 조각·임시 버프·주머니 UI 상태 초기화
	intro_active = false
	intro_step_index = 0
	intro_step_timer = 0.0
	intro_time = 0.0
	intro_step_elapsed = 0.0
	intro_advance_timer = 0.0
	intro_caption_shown = -1
	story_fragments.clear()
	explore_buff_timer = 0.0
	explore_buff_kind = ""
	pouch_ui_timer = 0.0
	pouch_ui_alpha = 0.0
	pouch_ui_reason = ""
	pouch_ui_slide = 0.0
	pouch_coin_fx.clear()
	pouch_ui_last_coins = king_coins
	pouch_full_notice_cd = 0.0
	play_notify_current = {}
	play_notify_last.clear()
	play_notify_clock = 0.0
	play_notify_shown_total = 0
	signpost_cooldown = 0.0
	move_hold_time = 0.0
	sailing_anim_timer = 0.0
	sailing_anim_from = region_idx
	sailing_anim_to = region_idx
	# Sprint 34A: 섬 이동 로딩 오버레이 · 시간 신호음 · 해질녘 귀가 상태 초기화 (텍스처 캐시 bg_v2_tex는 유지)
	island_load_timer = 0.0
	island_load_progress = 1.0
	island_load_last_region = region_idx
	rooster_crowed_tonight = false
	owl_schedule_active = false
	owl_active = false
	owl_elapsed = 0.0
	owl_env = 0.0
	owl_timer = 0.0
	dusk_homing_today = false
	# ---- Sprint 23: 섬 프로필(궁장 유무/합류, 월드 크기·테마·랜드마크) ----
	var regp: Dictionary = _get_region()
	var reg_has_general := bool(regp.get("has_general", true))
	if not reg_has_general:
		general_joined = false
	elif keep_voyage_progress:
		# Sprint 29: 강화도 이상(2단계+)은 기본 합류 — 첫 섬에서 궁장을 만나지 않고 출항해도 합류 상태가 유지된다
		general_joined = kept_general_joined or region_idx >= 2
	else:
		general_joined = region_idx >= 2
	general_present = general_joined
	general_join_event_active = false
	general_join_enemies = 0
	general_join_announced = false
	general_encounter_fx = 0.0
	general_encounter_kind = ""
	var gj_cfg0: Dictionary = regp.get("general_join", {}) if regp.get("general_join", {}) is Dictionary else {}
	general_join_x = float(gj_cfg0.get("x", 5800.0))
	general_join_radius = float(gj_cfg0.get("radius", 230.0))
	region_landmark = {}
	if regp.get("landmark", {}) is Dictionary and not (regp.get("landmark", {}) as Dictionary).is_empty():
		region_landmark = (regp.get("landmark", {}) as Dictionary).duplicate(true)
	night_reward_pool = 0
	brute_spawn_queue.clear()
	brute_spawn_index = 0
	mount_special_cd = 0.0
	mount_pouch_bonus = 0
	seal_track_timer = 0.0
	jangseung_warn_cd = 0.0
	jangseung_warn_timer = 0.0
	jangseung_warn_text = ""
	drop_gesture_active = false
	drop_gesture_timer = 0.0
	drop_gesture_total = 0
	drop_gesture_linger = 0.0
	key_drop_held = false
	key_drop_timer = 0.0
	pointer_down_dy = 0.0
	if not keep_voyage_progress:
		cleared_regions.clear()
		mount_stamina_bonus = 0
	water_time = 0.0
	water_y = ground_y + float(balance.get_value("water", "y_offset", 88.0))
	water_ripples.clear()
	weather_today = "clear"
	rain_intensity = 0.0
	rain_timer = 0.0
	rain_ripple_timer = 0.0
	weather_forced = ""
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
	royal_seal_age = 0.0
	seal_alert_timer = 0.0
	seal_slowmo_timer = 0.0
	seal_carrier_x = 0.0
	seal_stolen_time = 0.0
	game_over_kind = ""
	float_texts.clear()
	job_loss_flash_timer = 0.0
	tools_lost_events = 0
	vagrant_demote_events = 0
	village_collapse_timer = 0.0
	village_collapse_triggered = false
	if not keep_voyage_progress:
		hangang_route_passed = false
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
	# Sprint 21: 부랑자 리젠 — 하루 시작 직후 첫 보충 후 일정 간격으로 계속
	camp_respawn_timer = float(balance.get_value("vagrant_respawn", "first_delay_sec", 1.5))
	camp_spawn_toggle = 0

	# Sprint 14: 분산 배치 — data/balance.json layout 기준 (최소 간격 70px, 좌우 구역 역할 분산)
	var layout: Dictionary = balance.data.get("layout", {})
	walls = []
	var wall_cfg: Array = layout.get("walls", [
		{"id": "wall_L", "x": -620.0, "side": -1},
		{"id": "wall_R", "x": 620.0, "side": 1},
	])
	for wc in wall_cfg:
		var wside := int(wc.get("side", -1 if float(wc.get("x", 0.0)) < 0.0 else 1))
		walls.append({"id": str(wc.get("id", "wall_L" if wside < 0 else "wall_R")), "x": float(wc.get("x", 0.0)), "tier": 0, "hp": 0.0, "max_hp": 0.0, "coins": 0, "side": wside, "collapsed": false, "emergency_work": 0.0})
	# Sprint 21: 귀문 너머 외성 확장 슬롯 — 귀문을 봉인하면 바깥에 새 성벽을 세워 영토를 넓힌다 (3단계씩)
	var terr_cfg: Dictionary = balance.data.get("territory", {}) if balance.data.get("territory", {}) is Dictionary else {}
	for ow in (terr_cfg.get("outer_walls", []) as Array):
		if not (ow is Dictionary):
			continue
		var oside := int(ow.get("side", -1 if float(ow.get("x", 0.0)) < 0.0 else 1))
		walls.append({
			"id": str(ow.get("id", "wall_out")), "x": float(ow.get("x", 0.0)), "tier": 0, "hp": 0.0, "max_hp": 0.0, "coins": 0,
			"side": oside, "collapsed": false, "emergency_work": 0.0,
			"outer": true, "stage": int(ow.get("stage", 1)),
			"requires_portal": bool(ow.get("requires_portal", true)),
			"requires_wall": str(ow.get("requires_wall", "")),
			"label": str(ow.get("label", "외성 터")),
		})
	# Watchtowers (망루: 3 / Lv.2 4) — Sprint 14: 들판 망루 2곳 추가 (tower_W / tower_E)
	towers = []
	var tower_cfg: Array = layout.get("tower_sites", [
		{"id": "tower_L", "x": -540.0, "side": -1, "field": false},
		{"id": "tower_R", "x": 540.0, "side": 1, "field": false},
		{"id": "tower_W", "x": -1130.0, "side": -1, "field": true},
		{"id": "tower_E", "x": 1680.0, "side": 1, "field": true},
	])
	for tc in tower_cfg:
		var tside := int(tc.get("side", -1 if float(tc.get("x", 0.0)) < 0.0 else 1))
		towers.append({"id": str(tc.get("id", "tower_L")), "x": float(tc.get("x", 0.0)), "tier": 0, "coins": 0, "side": tside, "field": bool(tc.get("field", false)), "attack_timer": 0.0, "disrupted_timer": 0.0})
	# Town center (본진: 모닥불 -> 궁궐 문 -> 궁궐)
	town_center = {
		"x": float(balance.get_value("town_center", "x", 0.0)),
		"tier": 1,
		"max_tier": int(balance.get_value("town_center", "max_tier", 3)),
		"coins": 0,
	}
	# Fire cart sites (화차 -> 신기전)
	fire_carts.clear()
	var fc_sites: Array = layout.get("fire_cart_sites", balance.get_value("fire_cart", "sites", [-750.0, 820.0]))
	for si in range(fc_sites.size()):
		fire_carts.append({
			"id": "fire_cart_%d" % si,
			"x": float(fc_sites[si]),
			"tier": 0,
			"coins": 0,
			"attack_timer": 0.0,
			"side": -1 if float(fc_sites[si]) < 0.0 else 1,
		})
	# Tool shops (활 2, 망치 3, 낫 2) — 동쪽 저잣거리 구역
	shops = []
	var shop_cfg: Array = layout.get("shops", [
		{"id": "shop_bow", "x": 290.0}, {"id": "shop_hammer", "x": 370.0}, {"id": "shop_scythe", "x": 450.0},
	])
	var shop_meta := {
		"shop_bow": {"label": "활 상점(2)", "job": Job.ARCHER, "cost_key": "tool_bow"},
		"shop_hammer": {"label": "망치 상점(3)", "job": Job.BUILDER, "cost_key": "tool_hammer"},
		"shop_scythe": {"label": "낫 상점(2)", "job": Job.FARMER, "cost_key": "tool_scythe"},
	}
	for sc in shop_cfg:
		var sid := str(sc.get("id", "shop_bow"))
		# Sprint 25: 유배도는 기본 활 상점을 다시 연다(궁장 없음) · 궁장이 있는 섬은 궁장 합류 후 개방(archer_shop_requires_general)
		var shop_open := bool(regp.get("has_archer_shop", true))
		if shop_open and bool(regp.get("archer_shop_requires_general", false)) and not general_joined:
			shop_open = false
		if sid == "shop_bow" and not shop_open:
			continue
		var sm: Dictionary = shop_meta.get(sid, shop_meta["shop_bow"])
		shops.append({"id": sid, "label": str(sm["label"]), "x": float(sc.get("x", 290.0)), "job": int(sm["job"]), "cost": int(balance.get_value("costs", str(sm["cost_key"]), 2)), "stock": 0})
	# Farmlands (논: 건설 3, 수입 1/20s/칸) — 서쪽 농경 구역 / 동쪽 외곽
	farm_plots = []
	var fp_cfg: Array = layout.get("farm_plots", [{"x": -330.0, "side": -1}, {"x": 720.0, "side": 1}])
	for fpc in fp_cfg:
		farm_plots.append({"x": float(fpc.get("x", 0.0)), "side": int(fpc.get("side", -1 if float(fpc.get("x", 0.0)) < 0.0 else 1)), "built": false, "coins": 0})
	# Sprint 14: 사냥터(들판) 와 방랑자 캠프 — 사냥터를 막는 건물이 생기면 수용/모집이 줄어듦
	hunting_grounds.clear()
	var hg_cfg: Array = balance.data.get("hunting_grounds", [])
	for hg in hg_cfg:
		hunting_grounds.append({
			"id": str(hg.get("id", "")), "name": str(hg.get("name", "들판")),
			"x": float(hg.get("x", 0.0)), "radius": float(hg.get("radius", 260.0)),
			"max_wildlife": int(hg.get("max_wildlife", 2)), "camp_x": float(hg.get("camp_x", hg.get("x", 0.0))),
			"camp_block_radius": float(hg.get("camp_block_radius", 120.0)),
			"building_capacity_cost": int(hg.get("building_capacity_cost", 1)),
			"hunt_search_range": float(hg.get("hunt_search_range", 1400.0)),
		})
	camps = []
	for hg in hunting_grounds:
		camps.append({"x": float(hg["camp_x"])})
	if camps.is_empty():
		camps = [{"x": -1300.0}, {"x": 1430.0}]
	# Sprint 14 seq 80: 숲(완충·벌목) · 기력 회복 지점
	forests.clear()
	var f_cfg: Array = balance.data.get("forests", [])
	for fc0 in f_cfg:
		forests.append({
			"id": str(fc0.get("id", "")), "label": str(fc0.get("label", "숲")),
			"x": float(fc0.get("x", 0.0)), "radius": float(fc0.get("radius", 160.0)),
			"sign_x": float(fc0.get("sign_x", fc0.get("x", 0.0))),
			"trees": int(fc0.get("trees", 6)), "trees_left": int(fc0.get("trees", 6)),
			"warn_at": int(fc0.get("warn_at", 2)), "slow_mult": float(fc0.get("slow_mult", 0.85)),
			"near_kind": str(fc0.get("near_kind", "")), "near_label": str(fc0.get("near_label", "")),
			"near_x": float(fc0.get("near_x", 0.0)), "cut_orders": 0, "cut_work": 0.0,
			"warned": false, "gone": false,
		})
	# Sprint 16 (seq 88): 모든 벌목 가능 나무를 개별 트리 목록으로 관리
	# Sprint 18 (seq 107): 숲 군락은 작은 무리(3그루)로 줄이고, 나무를 맵 전 구간에 개별/작은 무리(2그루)로 흩어 배치
	tree_cfg = balance.data.get("trees", {}) if balance.data.get("trees", {}) is Dictionary else {}
	trees.clear()
	_tree_slow_idx_dirty = true
	cleared_lots.clear()
	var tree_rad := float(tree_cfg.get("radius", 68.0))
	var tree_slow := float(tree_cfg.get("slow_mult", 0.85))
	var order_thin := int(tree_cfg.get("order_cost_thin", 1))
	var order_thick := int(tree_cfg.get("order_cost_thick", 2))
	var yield_thin := int(tree_cfg.get("yield_thin", 1))
	var yield_thick := int(tree_cfg.get("yield_thick", 3))
	var thick_bonus := float(tree_cfg.get("thick_radius_bonus", 8.0))
	for f in forests:
		var total_t := int(f.get("trees", 3))
		var spread := float(f["radius"]) * float(f.get("spread_ratio", 0.55))
		for ti in range(total_t):
			var frac := 0.0 if total_t <= 1 else (-1.0 + 2.0 * float(ti) / float(total_t - 1))
			var tx := float(f["x"]) + frac * spread
			var thick_g := (ti == 1)
			trees.append({
				"id": "%s_t%d" % [str(f["id"]), ti], "x": tx, "radius": tree_rad + (thick_bonus if thick_g else 0.0), "slow_mult": tree_slow,
				"group": str(f["id"]), "zone": str(f.get("zone", "중심 마을")), "label": str(f["label"]) + (" 굵은 소나무" if thick_g else " 소나무"),
				"alive": true, "cleared": false, "cut_orders": 0, "cut_work": 0.0, "order_coins": 0,
				"thick": thick_g, "order_cost": order_thick if thick_g else order_thin, "yield_coins": yield_thick if thick_g else yield_thin,
				"phase": float(ti) * 0.73 + float(f["x"]) * 0.01,
				"height_mult": (1.06 if thick_g else 0.90) + 0.14 * float((ti * 37 + absi(int(f["x"]))) % 7) / 6.0,
			})
	for dc in (balance.data.get("dispersed_trees", []) as Array):
		if not (dc is Dictionary):
			continue
		var dx := float(dc.get("x", 0.0))
		var thick_d := bool(dc.get("thick", false))
		trees.append({
			"id": str(dc.get("id", "dt_%d" % trees.size())), "x": dx, "radius": tree_rad + (thick_bonus if thick_d else 0.0), "slow_mult": tree_slow,
			"group": "", "zone": str(dc.get("zone", "")), "label": str(dc.get("label", "들소나무")),
			"alive": true, "cleared": false, "cut_orders": 0, "cut_work": 0.0, "order_coins": 0,
			"thick": thick_d, "order_cost": order_thick if thick_d else order_thin, "yield_coins": yield_thick if thick_d else yield_thin,
			"phase": float(trees.size()) * 0.61,
			"height_mult": (1.08 if thick_d else 0.88) + 0.20 * float((absi(int(dx)) / 10) % 7) / 6.0,
		})
	stamina_spots.clear()
	var stam_cfg: Dictionary = balance.data.get("stamina", {})
	for sp0 in stam_cfg.get("spots", []):
		if sp0 is Dictionary:
			stamina_spots.append({"id": str(sp0.get("id", "")), "label": str(sp0.get("label", "회복 지점")), "x": float(sp0.get("x", 0.0)), "radius": float(stam_cfg.get("spot_radius", 90.0))})
	# Sprint 17: 모닥불 근처 사냥감 설정 + 5배 확장 맵 탐험 이벤트 로드
	campfire_wildlife_timer = 0.5
	cycle_index_campfire = 0
	_init_exploration_events()
	_init_hidden_pieces()
	_init_island_features()
	exposure_timer = float(balance.get_value("night_exposure", "spawn_interval_sec", 6.0))
	exposure_spawns = 0
	exposure_warned = false
	peddler_departed = false
	# Sprint 15: 옥·석재 기술·새 POI 상태 초기화 (Sprint 18: 목재 자원 제거)
	has_quarry_tech = false
	hermit_unlocked = kept_hermit if keep_voyage_progress else false
	statue_guard = false
	statue_harvest = false
	dropped_jades.clear()
	jade_stolen_total = 0
	jade_recovered_total = 0
	# Sprint 14: 외곽 전초기지
	outposts.clear()
	var op_cfg: Array = balance.data.get("outposts", [])
	for op in op_cfg:
		outposts.append({
			"id": str(op.get("id", "")), "label": str(op.get("label", "전초기지")),
			"x": float(op.get("x", 0.0)), "cost": int(op.get("cost", 6)),
			"required_town_tier": int(op.get("required_town_tier", 2)),
			"range": float(op.get("range", 320.0)), "damage": float(op.get("damage", 1.4)),
			"cooldown_sec": float(op.get("cooldown_sec", 1.3)),
			"coins": 0, "built": false, "site_ready": false, "build_work": 0.0, "attack_timer": 0.0,
		})
	# Sprint 14: 삽살개 동반자 발견 지점
	var cs_cfg: Dictionary = balance.data.get("companion_site", {})
	companion_site = {}
	if cs_cfg is Dictionary and not (cs_cfg as Dictionary).is_empty():
		companion_site = {
			"id": str(cs_cfg.get("id", "sapsal")), "label": str(cs_cfg.get("label", "삽살개 바위굴")),
			"x": float(cs_cfg.get("x", -2150.0)), "cost": int(cs_cfg.get("cost", 4)),
			"discover_radius": float(cs_cfg.get("discover_radius", 100.0)), "coins": 0,
		}
	has_sapsal = kept_sapsal if keep_voyage_progress else false
	companion_discovered = kept_companion_disc if keep_voyage_progress else false
	tools_stolen = 0
	bribes_used = 0
	dokkaebis_bribed = 0
	retaliation_timer = 0.0
	retreat_warning_timer = 0.0
	emergency_wall_idx = -1
	thief_warned_tonight = false
	flyer_warned_tonight = false
	thief_spawned_tonight = 0
	tonight_wave_plan.clear()
	wave_spawn_index = 0
	fish_jumps.clear()
	fish_jump_timer = 3.0
	blood_moon_eve_announced = false
	sapsal_bark_timer = 0.0
	# Portals (귀문) with HP & counterattack wave on destruction
	var reg: Dictionary = _get_region()
	var p_hp := float(reg.get("portal_hp", balance.get_value("portals", "hp", 60.0)))
	portals = [
		{"id": "portal_L", "x": left_portal_x, "side": -1, "hp": p_hp, "max_hp": p_hp, "destroyed": false},
		{"id": "portal_R", "x": right_portal_x, "side": 1, "hp": p_hp, "max_hp": p_hp, "destroyed": false},
	]
	# Sprint 17: 1차 작은 귀문 (기존 큰 귀문과 본진의 중간 지점, 양쪽 동일 구조)
	small_gates.clear()
	var sg_cfg: Dictionary = balance.data.get("small_gates", {})
	if not (sg_cfg is Dictionary):
		sg_cfg = {}
	var sg_hp := p_hp * float(sg_cfg.get("hp_ratio_to_big", 0.5))
	gate_spawn_toggle = {-1: 0, 1: 0}
	squad_target_small_side = 0
	var sg_left_x := float(balance.get_value("world", "small_gate_left_x", left_portal_x * 0.5))
	var sg_right_x := float(balance.get_value("world", "small_gate_right_x", right_portal_x * 0.5))
	small_gates.append({"id": "small_gate_L", "side": -1, "x": sg_left_x, "hp": sg_hp, "max_hp": sg_hp, "destroyed": false, "is_small_gate": true, "encounter_done": false})
	small_gates.append({"id": "small_gate_R", "side": 1, "x": sg_right_x, "hp": sg_hp, "max_hp": sg_hp, "destroyed": false, "is_small_gate": true, "encounter_done": false})
	counter_wave_triggered_count = 0
	squad_order_active = false
	squad_target_portal_idx = 1
	_reset_gate_march_state()

	# Mounts (기본 말 / 해태 / 청룡) — Sprint 13: 해태·청룡은 맵의 제단에서 발견·해금
	mount_stable_x = float(layout.get("mount_stable_x", balance.get_value("mounts", "stable_x", -230.0)))
	current_mount = "horse"
	if not keep_voyage_progress:
		haetae_unlocked = false
		cheongryong_unlocked = false
		haetae_discovered = false
		cheongryong_discovered = false
		bull_unlocked = false
		bull_discovered = false
		noru_unlocked = false
		noru_discovered = false
		tiger_unlocked = false
		tiger_discovered = false
	_apply_mount_stats("horse")
	# 탈것 발견 지대 (해태 석상 제단 / 청룡 연못)
	_mount_sites_runtime.clear()
	var ms_cfg: Dictionary = balance.data.get("mount_sites", {})
	if ms_cfg is Dictionary:
		for mid in _all_mount_site_ids():
			var mc: Dictionary = (ms_cfg as Dictionary).get(mid, {})
			if mc.is_empty():
				continue
			if int(mc.get("region_idx", 0)) != region_idx:
				# Sprint 23: 탈것은 섬마다 하나씩 — 현재 섬의 탈것 지대만 배치된다
				continue
			_mount_sites_runtime.append({
				"id": mid,
				"x": float(mc.get("x", 0.0)),
				"label": str(mc.get("label", mid)),
				"region_idx": int(mc.get("region_idx", 0)),
				"discover_radius": float(mc.get("discover_radius", 105.0)),
				"cost": int(mc.get("jade_cost", mc.get("unlock_cost", balance.get_value("costs", "mount_" + str(mid), 4)))),
				"required_town_tier": int(mc.get("required_town_tier", 0)),
				# Sprint 19: 영수 후반 획득 — 작은 귀문 봉쇄 조건 + 옥 슬롯 채우기 + 등장 이벤트
				"required_small_gate_breached": int(mc.get("required_small_gate_breached", 1)),
				"requires_hangang": bool(mc.get("requires_hangang", false)),
				"paid_jades": 0,
				"appear_style": str(mc.get("appear_style", "emerge")),
				"appear_sec": float(mc.get("appear_sec", 3.0)),
				"appear_banner": str(mc.get("appear_banner", "영수 강림!")),
				"appearing": false,
				"appear_t": 0.0,
				"fx_stage": 0,
				"coins": 0,
				# Sprint 30 (34번): 서식지 단서 — 울음소리·돌탑·힌트
				"habitat_sfx": str(mc.get("habitat_sfx", "")),
				"call_radius": float(mc.get("call_radius", 1500.0)),
				"call_timer": 0.0,
				"waystone_label": str(mc.get("waystone_label", mc.get("label", mid))),
				"hint_near": str(mc.get("hint_near", "")),
				"hint_mid": str(mc.get("hint_mid", "")),
				"hint_far": str(mc.get("hint_far", "")),
			})

	# Sprint 13: 조선소 & 판옥선 수리 단계
	shipyard = {
		"x": float(balance.get_value("shipyard", "x", 1350.0)),
		"name": str(balance.get_value("shipyard", "name", "조선소")),
		"ship_name": str(balance.get_value("shipyard", "ship_name", "판옥선")),
		"stages": balance.get_value("shipyard", "stages", []),
		"stage": 0,
		"coins": 0,
	}
	# Sprint 13: 탐험 랜드마크 (폐허 / 약수터 / 봉화대 / 뱃길 등대)
	landmarks.clear()
	var lm_cfg: Array = balance.data.get("landmarks", [])
	if lm_cfg is Array:
		for lm in lm_cfg:
			landmarks.append({
				"id": str(lm.get("id", "")),
				"label": str(lm.get("label", "랜드마크")),
				"x": float(lm.get("x", 0.0)),
				"cost": int(lm.get("cost", 3)),
				"reward": str(lm.get("reward", "")),
				"coins": 0,
				"opened": false,
			})
	# Sprint 13: 이정표 (본진 빠른 귀환)
	signposts.clear()
	var sp_cfg: Array = balance.data.get("signposts", [])
	if sp_cfg is Array:
		for sp in sp_cfg:
			signposts.append({"id": str(sp.get("id", "")), "x": float(sp.get("x", 0.0)), "label": str(sp.get("label", "이정표"))})
	# Sprint 15: 보석 상자(옥) · 채석장 · 은둔자 장수 · 석상
	jade_chests.clear()
	var jc_cfg: Array = balance.data.get("jade_chests", [])
	if jc_cfg is Array:
		for jc in jc_cfg:
			jade_chests.append({
				"id": str(jc.get("id", "")), "label": str(jc.get("label", "보석 상자")),
				"x": float(jc.get("x", 0.0)), "jades": int(jc.get("jades", 3)),
				"cost": int(jc.get("cost", balance.get_value("costs", "jade_chest", 2))),
				"coins": 0, "opened": false,
			})
	quarry = {}
	var q_cfg: Dictionary = balance.data.get("quarry", {})
	if q_cfg is Dictionary and not (q_cfg as Dictionary).is_empty():
		quarry = {
			"id": str(q_cfg.get("id", "quarry")), "label": str(q_cfg.get("label", "채석장")),
			"x": float(regp.get("quarry_x", q_cfg.get("x", 0.0))), "cost": int(q_cfg.get("cost", 10)),
			"coins": 0, "opened": false,
		}
		quarry["label"] = str(q_cfg.get("label", "채석장")) + " (서쪽 귀문 앞)"
	hermit = {}
	var h_cfg: Dictionary = balance.data.get("hermit", {})
	# Sprint 29 (25): 궁장(장수)이 없는 첫 섬에는 은둔자 장수(옥 3 각성)를 두지 않는다 — 비용만 쓰고 아무 일도 없던 경로 제거
	if bool(regp.get("has_general", true)) and h_cfg is Dictionary and not (h_cfg as Dictionary).is_empty():
		hermit = {
			"id": str(h_cfg.get("id", "hermit")), "label": str(h_cfg.get("label", "은둔자 장수")),
			"x": float(h_cfg.get("x", 0.0)), "cost": int(h_cfg.get("cost", balance.get_value("costs", "hermit_general", 3))),
			"general_damage_mult": float(h_cfg.get("general_damage_mult", 1.6)),
			"general_range_bonus": float(h_cfg.get("general_range_bonus", 80.0)),
			"opened": false,
		}
	stone_statues.clear()
	var st_cfg: Array = balance.data.get("stone_statues", [])
	if st_cfg is Array:
		for st0 in st_cfg:
			stone_statues.append({
				"id": str(st0.get("id", "")), "label": str(st0.get("label", "석상")),
				"x": float(st0.get("x", 0.0)), "cost": int(st0.get("cost", 2)),
				"buff": str(st0.get("buff", "")), "mult": float(st0.get("mult", 1.0)),
				"bonus": int(st0.get("bonus", 0)), "desc": str(st0.get("desc", "")),
				"opened": false,
			})
	if keep_voyage_progress:
		shipyard["stage"] = kept_ship_stage
		shipyard["coins"] = kept_ship_coins
		cleared_regions = kept_cleared
		haetae_discovered = kept_haetae_disc
		haetae_unlocked = kept_haetae_unl
		cheongryong_discovered = kept_cheong_disc
		cheongryong_unlocked = kept_cheong_unl
		bull_discovered = kept_bull_disc
		bull_unlocked = kept_bull_unl
		noru_discovered = kept_noru_disc
		noru_unlocked = kept_noru_unl
		tiger_discovered = kept_tiger_disc
		tiger_unlocked = kept_tiger_unl
		mount_stamina_bonus = kept_stamina_bonus
		_apply_mount_stats("horse")

	# Sprint 12: hidden shrine (오래된 성황당) & dice board (저잣거리 주사위)
	hidden_shrine = {
		"x": float(layout.get("hidden_shrine_x", balance.get_value("hidden_shrine", "x", 1110.0))),
		"cost": int(balance.get_value("hidden_shrine", "cost", 5)),
		"coins": 0,
		"opened": false,
	}
	dice_board = {
		"x": float(layout.get("dice_x", balance.get_value("dice_board", "x", 1010.0))),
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
		"x": float(layout.get("hidden_tree_x", -900.0)),
		"cost": int(balance.get_value("costs", "hidden_tree_cost", 3)),
		"coins": 0,
		"opened": false,
		"hint": "고목(3)",
	}
	# Gamble 1: Peddler's Bundle (보부상 봇짐)
	peddler = {
		"x": float(layout.get("peddler_x", balance.get_value("peddler", "x", 910.0))),
		"cost": int(balance.get_value("peddler", "cost", 3)),
		"daily_limit": int(balance.get_value("peddler", "daily_limit", 3)),
		"cooldown_sec": float(balance.get_value("peddler", "cooldown_sec", 15.0)),
		"purchases_today": 0,
		"cooldown_left": 0.0,
		"total_opened": 0,
		"last_outcome": "",
		"coins": 0,
	}
	last_peddler_result = ""
	# General AI: 궁장 (Master Archer) — Sprint 23: 유배도에는 없다가, 더 큰 섬에서 합류한다
	general = {
		"name": str(balance.get_value("general", "name", "장군")),
		"x": -48.0 if general_joined else general_join_x,
		"state": GeneralState.FOLLOW_KING,
		"bubble": "",
		"state_timer": 0.0,
		"attack_timer": 0.0,
		"target_wall_idx": -1,
		"chase_dir": 1.0,
		"impulse_triggered": false,
		"present": general_present,
		"joined": general_joined,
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

	# Starter units — Sprint 22: 출항(keep_voyage_progress) 시에는 새 섬 기본 주민 대신 승선 명단 유닛을 싣는다
	# Sprint 23: 시작 구성 = 활잡이 1명 + 목수 1명 (+ 방랑자 3) — balance.start_units
	if not keep_voyage_progress:
		var su_cfg: Dictionary = balance.data.get("start_units", {}) if balance.data.get("start_units", {}) is Dictionary else {}
		var sv: Array = layout.get("starter_vagrants", [-700.0, -1300.0, 1450.0])
		var n_vag := mini(int(su_cfg.get("vagrants", sv.size())), sv.size())
		for svi in range(n_vag):
			_spawn_unit(Job.VAGRANT, float(sv[svi]))
		for i_ar in range(int(su_cfg.get("archer", 1))):
			_spawn_unit(Job.ARCHER, -60.0 + float(i_ar) * 30.0)
		for i_bd in range(int(su_cfg.get("builder", 1))):
			_spawn_unit(Job.BUILDER, 60.0 + float(i_bd) * 30.0)

	# Starter wildlife in the hunting grounds (토끼/사슴)
	var sw: Array = layout.get("starter_wildlife", [
		{"kind": "rabbit", "zone": 0, "offset": -70.0}, {"kind": "rabbit", "zone": 0, "offset": 40.0},
		{"kind": "deer", "zone": 1, "offset": -40.0}, {"kind": "rabbit", "zone": 1, "offset": 90.0},
	])
	for sc2 in sw:
		var zi := clampi(int(sc2.get("zone", 0)), 0, maxi(0, hunting_grounds.size() - 1))
		var zx := 0.0 if hunting_grounds.is_empty() else float(hunting_grounds[zi]["x"])
		_spawn_wildlife(str(sc2.get("kind", "rabbit")), zx + float(sc2.get("offset", 0.0)))
	# Sprint 17: 모닥불 근처 초기 사냥감 (상한 start_count)
	var cf_start := int(campfire_wildlife_cfg.get("start_count", 2))
	for cf_i in range(cf_start):
		_spawn_campfire_wildlife()
	# Sprint 18: 보부상 상시 NPC · 비용 슬롯 · 이동/기력 · 터 상태 초기화
	_init_merchant()
	speed_tier = 0
	speed_tier_override = -1
	stamina_tired = false
	pointer_press_origin = Vector2.ZERO
	pointer_drag_dist = 0.0
	slot_fly_fx.clear()
	slot_burst_fx.clear()
	coin_seq = 0
	cleared_wildlife_timer = float(balance.get_value("trees", "cleared_wildlife_sec", 24.0)) if balance.get_value("trees", "cleared_wildlife_sec", 24.0) is float or balance.get_value("trees", "cleared_wildlife_sec", 24.0) is int else 24.0
	king_hit_count = 0
	total_delivered_coins = 0
	total_tree_coins = 0
	total_slot_paid = 0
	_apply_region_map_scale()
	_hide_overlays()


# =========================================================
# Sprint 15: 자원(목재·옥·석재 기술) · 개발자/유저 모드 · 레이아웃 점검 helpers
# =========================================================
# =========================================================
# Sprint 18: 엽전 단일 경제 · 물리 엽전 · 비용 슬롯 연출 · 건축 시간 · 보부상
# =========================================================
func _init_merchant() -> void:
	var m: Variant = balance.data.get("merchant", {})
	if not (m is Dictionary):
		m = {}
	merchant = {
		"id": "merchant",
		"x": float(m.get("home_x", 150.0)),
		"home_x": float(m.get("home_x", 150.0)),
		"mode": "home",
		"timer": 0.0,
		"first_gift_done": false,
		"trip_count": 0,
		"target_x": 0.0,
		"label": str(m.get("label", "보부상")),
	}


func _construction_sec(key: String) -> float:
	var t: Variant = balance.get_value("construction", "times_sec", {})
	if t is Dictionary:
		return maxf(0.1, float((t as Dictionary).get(key, 3.0)))
	return 3.0


func _begin_construction(site: Dictionary, key: String, target_tier: int = 0) -> void:
	site["constructing"] = true
	site["build_work"] = 0.0
	site["build_sec"] = _construction_sec(key)
	site["build_key"] = key
	site["build_target"] = target_tier
	site["assigned_builders"] = 0


func _builder_factor(cnt: int) -> float:
	var arr: Array = balance.get_value("construction", "builder_factor", [0.0, 1.0, 1.6, 2.1, 2.5, 2.8])
	if cnt <= 0:
		return 0.0
	return float(arr[clampi(cnt, 0, arr.size() - 1)])


func _pick_construction_site(sites: Array[Dictionary], ux: float, max_builders: int, prefer_x: float = -1.0) -> Dictionary:
	# Sprint 25: 목수 분산·협동 배정 규칙
	#  ① 이번 프레임에 배정된 목수가 가장 적은 현장(→ 건설 요청이 여러 개면 목수들이 흩어진다)
	#  ② 같으면 목수와 가장 가까운 현장 ③ 그래도 같으면 왼쪽 현장
	#  → 목수가 현장 수보다 많으면 모든 현장에 1명씩 선 뒤, 가까운 현장에 추가 인원이 붙어 협동 가속(x1.6·x2.1·x2.5·x2.8)
	var best: Dictionary = {}
	var best_assigned := 1_000_000
	var best_dist := INF
	var best_x := INF
	# Sprint 34A: 어제 하던 건설 위치(prefer_x)가 아직 공사 중이면 먼저 이어 짓는다
	if prefer_x >= 0.0:
		for site in sites:
			if absf(float(site.get("x", -1.0e9)) - prefer_x) <= 1.0 and (bool(site.get("constructing", false)) or bool(site.get("site_ready", false))) and int(site.get("assigned_builders", 0)) < max_builders:
				return site
	for site in sites:
		if not (bool(site.get("constructing", false)) or bool(site.get("site_ready", false))):
			continue
		var assigned := int(site.get("assigned_builders", 0))
		if assigned >= max_builders:
			continue
		var sx := float(site.get("x", 0.0))
		var dist := absf(sx - ux)
		if assigned < best_assigned or (assigned == best_assigned and (dist < best_dist - 0.01 or (absf(dist - best_dist) <= 0.01 and sx < best_x))):
			best = site
			best_assigned = assigned
			best_dist = dist
			best_x = sx
	return best


func _get_construction_sites() -> Array[Dictionary]:
	# 건축 중이거나 결제 후 목수 작업을 기다리는 사이트 전부 (outposts 포함)
	var out: Array[Dictionary] = []
	for w in walls:
		if bool(w.get("constructing", false)):
			out.append(w)
	for t in towers:
		if bool(t.get("constructing", false)):
			out.append(t)
	for fc in fire_carts:
		if bool(fc.get("constructing", false)):
			out.append(fc)
	for fp in farm_plots:
		if bool(fp.get("constructing", false)):
			out.append(fp)
	for op in outposts:
		if bool(op.get("constructing", false)) or bool(op.get("site_ready", false)):
			out.append(op)
	for lot in cleared_lots:
		if bool(lot.get("constructing", false)):
			out.append(lot)
	if bool(town_center.get("constructing", false)):
		out.append(town_center)
	return out


func _complete_construction(site: Dictionary) -> void:
	var key := str(site.get("build_key", ""))
	site["constructing"] = false
	site["build_work"] = 0.0
	var sx := float(site.get("x", 0.0))
	_spawn_particles("build", sx, 14)
	play_sfx("build")
	if key.begins_with("wall_tier_"):
		var nt := int(site.get("build_target", int(site.get("tier", 0)) + 1))
		site["tier"] = nt
		var hp_arr: Array = balance.get_value("walls", "hp_by_tier", [0, 30, 70, 140])
		site["max_hp"] = float(hp_arr[clampi(nt, 0, hp_arr.size() - 1)])
		site["hp"] = float(site["max_hp"])
		site["collapsed"] = false
		if bool(site.get("outer", false)):
			var tb_out := get_territory_bounds()
			add_banner("%s %s 완성! 영토가 넓어졌습니다 (%d ~ %d · HP %.0f)" % [str(site.get("label", "외성")), "목책" if nt == 1 else "석벽 Lv.%d" % nt, int(tb_out.x), int(tb_out.y), float(site["max_hp"])], 3.2)
		else:
			add_banner("%s 완성! (HP %.0f)" % ["목책" if nt == 1 else "석벽 Lv.%d" % nt, float(site["max_hp"])], 2.2)
		_autosave("build_wall_%s_t%d" % [str(site.get("id", "wall")), nt])
	elif key.begins_with("tower_tier_"):
		var nt2 := int(site.get("build_target", int(site.get("tier", 0)) + 1))
		site["tier"] = nt2
		site["attack_timer"] = 0.0
		add_banner("%s 완성!" % ("목조 망루 Lv.1" if nt2 == 1 else "석탑 망루 Lv.2"), 2.5)
		_autosave("build_tower_%s_t%d" % [str(site.get("id", "tower")), nt2])
	elif key == "town_tier_2" or key == "town_tier_3":
		var nt3 := int(site.get("build_target", int(site.get("tier", 1)) + 1))
		site["tier"] = nt3
		add_banner("본진 성장: %s! %s" % [_town_label(nt3), _town_unlock_text(nt3)], 3.0)
		_autosave("build_town_t%d" % nt3)
	elif key.begins_with("fire_cart_tier_"):
		var nt4 := int(site.get("build_target", int(site.get("tier", 0)) + 1))
		site["tier"] = nt4
		site["attack_timer"] = 0.0
		var tiers: Array = balance.get_value("fire_cart", "tiers", [])
		var flbl := str(tiers[nt4].get("label", "화차")) if nt4 < tiers.size() else "화차"
		add_banner("%s 설치 완료!" % flbl, 2.5)
		_autosave("build_fire_cart_%s_t%d" % [str(site.get("id", "fc")), nt4])
	elif key == "farm_plot" or key == "cleared_farm":
		site["built"] = true
		site["coins"] = 0
		if key == "cleared_farm":
			farm_plots.append({"x": sx, "side": -1 if sx < 0.0 else 1, "built": true, "coins": 0})
			site["farm_index"] = farm_plots.size() - 1
			add_banner("벌목 터에 논 완성! 농민이 수확하면 엽전을 물고 다니다가 세자 앞에서 뱉습니다", 2.8)
		else:
			add_banner("논 완성! 농민이 수확하면 엽전을 물고 다니다가 세자 앞에서 뱉습니다", 2.5)
		_autosave("build_farm")
	elif key == "outpost":
		site["site_ready"] = false
		site["built"] = true
		add_banner("%s 건설 완료! 밤마다 들판을 사수합니다" % str(site.get("label", "전초기지")), 3.0)
		_autosave("build_%s" % str(site.get("id", "outpost")))
	else:
		add_banner("공사 완료!", 2.0)


func _spawn_single_coin(x: float, vx: float = 0.0, kind: String = "burst", h: float = 30.0) -> int:
	# 물리 엽전 1닢 — vx(튕김 속도)와 h(공중 높이)로 굴러·튀어 떨어진다
	coin_seq += 1
	dropped_coins.append({
		"x": clampf(x, world_min_x + 20.0, world_max_x - 20.0), "age": 0.0, "claimed": false,
		"vx": vx, "h": h, "bait": kind == "bait", "from_hit": kind == "hit",
		"cid": coin_seq, "kind": kind, "no_sniff": kind == "reward",
	})
	return coin_seq


func _spawn_coin_burst(amount: int, x: float, spread_px: float = 120.0, kind: String = "burst") -> void:
	# 수입·보상·피격 드랍을 전부 '바닥에 떨어지는 물리 엽전'으로 통일한다
	if amount <= 0:
		return
	for i in range(amount):
		var t := 0.0 if amount <= 1 else (float(i) / float(amount - 1)) * 2.0 - 1.0
		var cx := x + t * spread_px * 0.5 + sin(float(i) * 2.3) * 12.0
		var vx := t * spread_px * 1.1
		var hh := 34.0 + absf(t) * 24.0
		if kind == "hit":
			# 피격 시 세자 앞에서 사방으로 튀어 오른다
			vx = t * 190.0 + sin(float(i) * 1.7) * 55.0
			hh = 48.0 + absf(t) * 34.0
		_spawn_single_coin(cx, vx, kind, hh)


func _spawn_slot_fly(from_x: float, to_x: float, count: int = 1, kind: String = "coin") -> void:
	# 지불된 엽전(또는 옥)이 세자 → 대상 머리 위 비용 슬롯으로 날아가는 연출
	for i in range(maxi(1, count)):
		slot_fly_fx.append({"from_x": from_x, "to_x": to_x, "age": -0.05 * float(i), "life": 0.36, "kind": kind})
	if slot_fly_fx.size() > 48:
		slot_fly_fx = slot_fly_fx.slice(slot_fly_fx.size() - 48)


func _spawn_slot_burst(x: float, paid: int, total: int, life: float = 0.55) -> void:
	# 버튼으로 내는 비용(무관 승진·화포장·주사위 등)의 슬롯 채우기 연출
	slot_burst_fx.append({"x": x, "paid": paid, "total": total, "age": 0.0, "life": life})


func _on_coin_paid(cx: float) -> void:
	total_slot_paid += 1
	_spawn_slot_fly(king_x, cx, 1)
	play_sfx("coin")
	_spawn_particles("coin", cx, 2)


func _update_slot_fx(delta: float) -> void:
	for i in range(slot_fly_fx.size() - 1, -1, -1):
		slot_fly_fx[i]["age"] = float(slot_fly_fx[i]["age"]) + delta
		if float(slot_fly_fx[i]["age"]) >= float(slot_fly_fx[i]["life"]):
			slot_fly_fx.remove_at(i)
	for i in range(slot_burst_fx.size() - 1, -1, -1):
		slot_burst_fx[i]["age"] = float(slot_burst_fx[i]["age"]) + delta
		if float(slot_burst_fx[i]["age"]) >= float(slot_burst_fx[i]["life"]):
			slot_burst_fx.remove_at(i)


func _update_merchant(delta: float) -> void:
	# Sprint 18: 보부상 상시 NPC — 첫 방문 무료 8엽전, 1엽전을 주면 멀리 다녀와 8엽전을 왕 앞에 뿌린다
	if merchant.is_empty():
		return
	var mcfg: Dictionary = balance.data.get("merchant", {}) if balance.data.get("merchant", {}) is Dictionary else {}
	var mx := float(merchant.get("x", merchant.get("home_x", 150.0)))
	var home := float(merchant.get("home_x", 150.0))
	var mode := str(merchant.get("mode", "home"))
	var arrive_r := float(mcfg.get("arrive_radius", 110.0))
	if mode == "home":
		merchant["x"] = move_toward(mx, home, 220.0 * delta)
		merchant["timer"] = maxf(0.0, float(merchant.get("timer", 0.0)) - delta)
		if not bool(merchant.get("first_gift_done", false)) and absf(king_x - float(merchant["x"])) <= arrive_r:
			merchant["first_gift_done"] = true
			var gift := int(mcfg.get("first_gift_coins", 8))
			_spawn_coin_burst(gift, float(merchant["x"]), 90.0, "burst")
			add_banner("보부상 첫 방문 — 엽전 %d닢을 뿌립니다! 1엽전을 주면 멀리 다녀와 8엽전으로 돌아옵니다" % gift, 3.4)
			play_sfx("coin")
			_autosave("merchant_first_gift")
	elif mode == "away":
		var target := float(merchant.get("target_x", home + float(mcfg.get("depart_distance", 560.0))))
		merchant["x"] = move_toward(mx, target, 240.0 * delta)
		merchant["timer"] = float(merchant.get("timer", 0.0)) - delta
		if float(merchant["timer"]) <= 0.0:
			merchant["mode"] = "return"
			merchant["timer"] = 0.0
	elif mode == "return":
		var front := king_x + 46.0 * (1.0 if king_x <= home else -1.0)
		merchant["x"] = move_toward(mx, front, 260.0 * delta)
		merchant["timer"] = float(merchant.get("timer", 0.0)) + delta
		if absf(float(merchant["x"]) - front) <= 24.0 or float(merchant["timer"]) > 8.0:
			var ret := int(mcfg.get("return_coins", 8))
			_spawn_coin_burst(ret, float(merchant["x"]), 80.0, "burst")
			add_banner("보부상이 돌아와 엽전 %d닢을 뿌립니다!" % ret, 2.8)
			play_sfx("coin")
			merchant["trip_count"] = int(merchant.get("trip_count", 0)) + 1
			merchant["mode"] = "home"
			# Sprint 20: 귀환 후 재출발 쿨다운 — 한 번 다녀오면 rest_cooldown_sec 동안 쉰다
			merchant["timer"] = float(mcfg.get("rest_cooldown_sec", 65.0))
			_autosave("merchant_return")


func _merchant_offer_coin() -> bool:
	if merchant.is_empty():
		return false
	var mcfg: Dictionary = balance.data.get("merchant", {}) if balance.data.get("merchant", {}) is Dictionary else {}
	var mode_now := str(merchant.get("mode", "home"))
	if mode_now != "home":
		add_yeopjeon(1)
		add_banner("보부상이 멀리 다녀오는 중입니다 (남은 시간 %.0f초)" % maxf(0.0, float(merchant.get("timer", 0.0))), 2.0)
		return false
	if float(merchant.get("timer", 0.0)) > 0.0:
		# Sprint 20: 귀환 직후 재출발 쿨다운 — 엽전을 돌려주고 남은 시간을 알린다
		add_yeopjeon(1)
		add_banner("보부상이 쉬고 있습니다 — 다음 출발까지 %.0f초" % float(merchant.get("timer", 0.0)), 2.0)
		return false
	var home := float(merchant.get("home_x", 150.0))
	var coin_cost := int(mcfg.get("advance_cost", 1))
	merchant["coins"] = int(merchant.get("coins", 0)) + 1
	if int(merchant["coins"]) < coin_cost:
		return true
	merchant["coins"] = 0
	merchant["mode"] = "away"
	merchant["timer"] = float(mcfg.get("trip_sec", 12.0))
	var dir := 1.0 if king_x >= home else -1.0
	merchant["target_x"] = clampf(home + dir * float(mcfg.get("depart_distance", 560.0)), world_min_x + 60.0, world_max_x - 60.0)
	add_banner("보부상에게 엽전 %d닢 — 멀리 다녀와서 엽전 %d닢으로 돌아옵니다 (약 %.0f초)" % [coin_cost, int(mcfg.get("return_coins", 8)), float(mcfg.get("trip_sec", 12.0))], 3.0)
	_autosave("merchant_trip")
	return true


func _update_cleared_lots(delta: float) -> void:
	# Sprint 18: 벌목 터 — 풀밭이 되어 시간이 지나면 사냥감이 찾아온다 (겨울 제외)
	if cleared_lots.is_empty():
		return
	if phase != Phase.DAY and phase != Phase.DUSK_WARNING:
		return
	if is_winter():
		return
	cleared_wildlife_timer -= delta
	if cleared_wildlife_timer > 0.0:
		return
	cleared_wildlife_timer = 24.0
	for lot in cleared_lots:
		var lx := float(lot.get("x", 0.0))
		if absf(lx - king_x) > 2400.0:
			continue
		var has_w := false
		for w in wildlife:
			if absf(float(w["x"]) - lx) <= 110.0:
				has_w = true
				break
		if has_w:
			continue
		_spawn_wildlife("rabbit", clampf(lx + 24.0, world_min_x + 120.0, world_max_x - 120.0))
		lot["wildlife"] = true
		break


func _rebuild_cleared_lots_from_trees() -> void:
	# 구 세이브 호환: 벌목된 나무 자리에 터(cleared lot)가 없으면 새로 만든다
	for t in trees:
		if bool(t.get("alive", true)):
			continue
		var tx := float(t["x"])
		var found := false
		for lot in cleared_lots:
			if absf(float(lot.get("x", 0.0)) - tx) <= 12.0:
				found = true
				break
		if not found:
			cleared_lots.append({"x": tx, "tree_id": str(t.get("id", "")), "built": false, "constructing": false, "coins": 0, "build_work": 0.0, "build_sec": 0.0, "build_key": "", "build_target": 0, "assigned_builders": 0, "thick": bool(t.get("thick", false)), "wildlife": false})


func _unit_coin_cap(job: int) -> int:
	match job:
		Job.ARCHER: return int(balance.get_value("units", "archer_coin_cap", 11))
		Job.FARMER: return int(balance.get_value("units", "farmer_coin_cap", 14))
		Job.BUILDER: return int(balance.get_value("units", "builder_coin_cap", 6))
		Job.OFFICER: return int(balance.get_value("units", "officer_coin_cap", 11))
	return 0


func _give_unit_coins(u: Dictionary, n: int, x: float, spill_kind: String = "burst") -> int:
	# 수입 엽전은 자동 입금되지 않는다 — 주민이 들고 다니다가 세자 앞에서 뱉는다
	if n <= 0:
		return 0
	var cap := _unit_coin_cap(int(u["job"]))
	var cur := int(u.get("carry_coins", 0))
	var fit := maxi(0, mini(n, cap - cur))
	u["carry_coins"] = cur + fit
	if n - fit > 0:
		_spawn_coin_burst(n - fit, x, 46.0, spill_kind)
	return fit


func _update_carried_delivery(u: Dictionary, delta: float) -> bool:
	# 세자가 가까이에서 천천히 움직이거나 멈추면 보유 엽전을 하나씩 뱉어 바닥에 떨어뜨린다
	if int(u.get("carry_coins", 0)) <= 0:
		return false
	if _unit_coin_cap(int(u["job"])) <= 0:
		return false
	var ux := float(u["x"])
	var deliver_r := float(balance.get_value("units", "deliver_radius", 150.0))
	if absf(ux - king_x) > deliver_r:
		return false
	# 전력질주 중에는 뱉지 않는다 (천천히 걷거나 멈출 때만)
	if king_moving and speed_tier >= 2:
		return false
	u["deliver_timer"] = maxf(0.0, float(u.get("deliver_timer", 0.0)) - delta)
	if float(u["deliver_timer"]) <= 0.0:
		u["deliver_timer"] = float(balance.get_value("units", "deliver_interval_sec", 0.32))
		u["carry_coins"] = int(u["carry_coins"]) - 1
		total_delivered_coins += 1
		var dir := signf(king_x - ux)
		if dir == 0.0:
			dir = 1.0
		var drop_x := ux + dir * 14.0
		_spawn_single_coin(drop_x, dir * float(balance.get_value("units", "deliver_coin_spit_speed", 90.0)) * 0.6, "burst", 20.0)
	return true


func get_total_jades() -> int:
	return king_jades + vault_jades


func spend_jades(amount: int) -> bool:
	if amount <= 0:
		return true
	if get_total_jades() < amount:
		return false
	var from_pouch := mini(king_jades, amount)
	king_jades -= from_pouch
	var remain := amount - from_pouch
	if remain > 0:
		vault_jades = maxi(0, vault_jades - remain)
	return true


func grant_jades(amount: int) -> int:
	# 보석 상자 보상: 주머니에 먼저, 자리가 모자라면 금고로
	var js := maxi(1, int(balance.get_value("pouch", "jade_slots", 3)))
	var fit := mini(amount, get_pouch_free() / js)
	king_jades += fit
	vault_jades += amount - fit
	return amount


func get_unlocked_x_range() -> Vector2:
	# Sprint 17: 5배 확장 맵 — 초반부터 막지 않고 끝까지 탐험 가능 (위험은 밤 귀환 시간으로 만든다)
	if bool(balance.get_value("sectors", "free_exploration", false)):
		return Vector2(world_min_x, world_max_x)
	# (이전 규칙) 본진 단계에 따라 열린 구역 범위
	var lo := world_min_x
	var hi := world_max_x
	var secs: Array = balance.get_value("sectors", "list", [])
	for sc in secs:
		if get_town_tier() < int(sc.get("unlock_town_tier", 1)):
			var xmn := float(sc.get("x_min", 0.0))
			var xmx := float(sc.get("x_max", 0.0))
			if xmx <= 0.0:
				lo = maxf(lo, xmx)
			elif xmn >= 0.0:
				hi = minf(hi, xmn)
	return Vector2(lo, hi)


# =========================================================
# Sprint 17: 모닥불 사냥감 · 2단계 귀문 · 5배 맵 탐험 이벤트 · 컬링
# =========================================================
func _init_exploration_events() -> void:
	exploration_events.clear()
	var ev_cfg: Dictionary = balance.data.get("exploration_events", {})
	if ev_cfg is Dictionary:
		campfire_wildlife_cfg = balance.data.get("campfire_wildlife", {})
		if not (campfire_wildlife_cfg is Dictionary):
			campfire_wildlife_cfg = {}
		for ev0 in (ev_cfg.get("events", []) as Array):
			if not (ev0 is Dictionary):
				continue
			exploration_events.append({
				"id": str(ev0.get("id", "exp_%d" % exploration_events.size())),
				"kind": str(ev0.get("kind", "jade_chest")),
				"label": str(ev0.get("label", "탐험 지점")),
				"x": float(ev0.get("x", 0.0)),
				"cost": int(ev0.get("cost", 0)),
				"coins_base": float(ev0.get("coins_base", 0.0)),
				"jades_base": int(ev0.get("jades_base", 0)),
				"jades_per_band": int(ev0.get("jades_per_band", 0)),
				"wood_base": int(ev0.get("wood_base", 0)),
				"wood_per_band": int(ev0.get("wood_per_band", 0)),
				"talisman_from_band": int(ev0.get("talisman_from_band", 99)),
				"ambush_base": int(ev0.get("ambush_base", 0)),
				"ambush_per_band": int(ev0.get("ambush_per_band", 0)),
				"coins": 0,
				"completed": false,
				"triggered": false,
				"ambush_alive": 0,
				"story": str(ev0.get("story", "")),
				"buff": str(ev0.get("buff", "")),
			})


func _init_island_features() -> void:
	# Sprint 24: 섬마다 하나씩 있는 보장된 옥 획득처 + 섬 고유 이벤트 2곳
	island_jade_site = {}
	island_events.clear()
	var regp: Dictionary = _get_region()
	var js_v: Variant = regp.get("island_jade_site", {})
	if js_v is Dictionary and not (js_v as Dictionary).is_empty():
		var js: Dictionary = js_v
		island_jade_site = {
			"id": str(js.get("id", "island_jade")),
			"kind": str(js.get("kind", "sealed_chest")),
			"label": str(js.get("label", "섬의 옥 획득처")),
			"x": float(js.get("x", 0.0)),
			"cost": int(js.get("cost", 2)),
			"jades": int(js.get("jades", 2)),
			"desc": str(js.get("desc", "")),
			"coins": 0,
			"opened": false,
		}
	var evs_v: Variant = regp.get("island_events", [])
	if evs_v is Array:
		for iev0 in (evs_v as Array):
			if not (iev0 is Dictionary):
				continue
			var iev: Dictionary = iev0
			island_events.append({
				"id": str(iev.get("id", "isl_%d" % island_events.size())),
				"kind": str(iev.get("kind", "exile_story")),
				"label": str(iev.get("label", "섬 고유 이벤트")),
				"x": float(iev.get("x", 0.0)),
				"cost": int(iev.get("cost", 1)),
				"coins_base": int(iev.get("coins_base", 0)),
				"jades_base": int(iev.get("jades_base", 0)),
				"story": str(iev.get("story", "")),
				"buff": str(iev.get("buff", "")),
				"coins": 0,
				"completed": false,
			})


func get_island_jade_reward() -> int:
	return int(island_jade_site.get("jades", 2))


func get_island_jade_guide_text() -> String:
	if island_jade_site.is_empty():
		return ""
	if bool(island_jade_site.get("opened", false)):
		return "%s (개방됨) — 이 섬의 보장 옥 획득처는 이미 열었습니다" % str(island_jade_site["label"])
	return "%s — [엽전 떨어뜨리기] %d닢으로 열면 옥 %d개 (섬 보장 획득처 · 유한)\n%s" % [str(island_jade_site["label"]), int(island_jade_site.get("cost", 2)), int(island_jade_site.get("jades", 2)), str(island_jade_site.get("desc", ""))]


func get_island_event_reward(ev: Dictionary) -> Dictionary:
	return {"coins": int(ev.get("coins_base", 0)), "jades": int(ev.get("jades_base", 0)), "story": str(ev.get("story", "")), "buff": str(ev.get("buff", ""))}


func get_island_event_guide_text(ev: Dictionary) -> String:
	if bool(ev.get("completed", false)):
		return "%s — 완료됨" % str(ev.get("label", "섬 고유 이벤트"))
	var rw := get_island_event_reward(ev)
	var parts: Array = []
	if int(rw["coins"]) > 0: parts.append("엽전 %d" % int(rw["coins"]))
	if int(rw["jades"]) > 0: parts.append("옥 %d" % int(rw["jades"]))
	if str(rw["story"]) != "": parts.append("이야기 조각")
	if str(rw["buff"]) != "": parts.append("%d초 사기 버프" % int(balance.get_value("exploration_events", "buff_sec", 20.0)))
	return "%s — [엽전 떨어뜨리기] %d닢 (보상: %s)" % [str(ev.get("label", "섬 고유 이벤트")), int(ev.get("cost", 1)), ", ".join(PackedStringArray(parts))]


func grant_story_fragment(story: String) -> bool:
	if story == "" or story_fragments.has(story):
		return false
	story_fragments.append(story)
	return true


func apply_explore_buff(buff: String) -> void:
	if buff == "":
		return
	explore_buff_kind = buff
	explore_buff_timer = float(balance.get_value("exploration_events", "buff_sec", 20.0))
	if buff == "morale":
		morale_timer = maxf(morale_timer, explore_buff_timer)


func get_story_fragments_text() -> String:
	if story_fragments.is_empty():
		return ""
	return "이야기 조각 %d개: %s" % [story_fragments.size(), ", ".join(PackedStringArray(story_fragments))]


# =========================================================
# Sprint 35: 이야기 조각 6종 도감 (기존 데이터 제목·본문만 표시 · 새 스토리 문구 0)
# =========================================================
func _codex_has_story(entries: Array, story: String) -> bool:
	for e in entries:
		if str(e.get("story", "")) == story:
			return true
	return false


func get_story_codex_entries() -> Array:
	# 데이터에서 6개 이야기 조각을 순서대로 추출: 섬 이벤트 4 (유배도·더 큰 섬·강화도·한양 본토) + 탐험 이벤트 2
	var out: Array = []
	var regs: Array = balance.data.get("regions", []) if balance != null else []
	for i in range(regs.size()):
		if not (regs[i] is Dictionary):
			continue
		var reg: Dictionary = regs[i]
		var isl_name := str(reg.get("island_name", reg.get("name", "제%d섬" % (i + 1))))
		for ev in (reg.get("island_events", []) as Array):
			if not (ev is Dictionary):
				continue
			var story := str((ev as Dictionary).get("story", ""))
			if story == "" or _codex_has_story(out, story):
				continue
			out.append({
				"id": str((ev as Dictionary).get("id", "")), "story": story,
				"label": str((ev as Dictionary).get("label", "")),
				"source": "island", "region_idx": i, "island_name": isl_name,
				"hint": "%s · 섬 이벤트" % isl_name,
			})
	var ex_v: Variant = balance.data.get("exploration_events", {}) if balance != null else {}
	var ex_cfg: Dictionary = ex_v if ex_v is Dictionary else {}
	for ev in (ex_cfg.get("events", []) as Array):
		if not (ev is Dictionary):
			continue
		var story2 := str((ev as Dictionary).get("story", ""))
		if story2 == "" or _codex_has_story(out, story2):
			continue
		var lbl := str((ev as Dictionary).get("label", ""))
		var hint := "탐험 이벤트"
		var lp := lbl.find("(")
		if lp != -1:
			var inner := lbl.substr(lp + 1).replace(")", "").strip_edges()
			if inner != "":
				hint = "탐험 이벤트 · " + inner
		out.append({
			"id": str((ev as Dictionary).get("id", "")), "story": story2, "label": lbl,
			"source": "explore", "region_idx": -1, "island_name": "", "hint": hint,
		})
	return out


func is_story_fragment_collected(story: String) -> bool:
	return story_fragments.has(story)


func get_story_codex_progress_text() -> String:
	var entries := get_story_codex_entries()
	var got := 0
	for e in entries:
		if story_fragments.has(str(e.get("story", ""))):
			got += 1
	return "수집 %d/%d" % [got, entries.size()]


func open_story_codex() -> void:
	story_codex_open = true
	_refresh_story_codex()
	if story_codex_overlay != null:
		story_codex_overlay.visible = true


func close_story_codex() -> void:
	story_codex_open = false
	if story_codex_overlay != null:
		story_codex_overlay.visible = false


func toggle_story_codex() -> void:
	if story_codex_open:
		close_story_codex()
	else:
		open_story_codex()


func _refresh_story_codex() -> void:
	# 오버레이를 열 때만 호출 — 닫힘 상태(평상시 플레이)에서는 draw/sim 비용 0
	story_codex_refresh_count += 1
	story_codex_entry_texts = []
	if story_codex_list == null:
		return
	for ch in story_codex_list.get_children():
		story_codex_list.remove_child(ch)
		ch.queue_free()
	var entries := get_story_codex_entries()
	var got_n := 0
	for e in entries:
		var got := story_fragments.has(str(e["story"]))
		if got:
			got_n += 1
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(446, 144)
		var sb := StyleBoxFlat.new()
		sb.corner_radius_top_left = 10
		sb.corner_radius_top_right = 10
		sb.corner_radius_bottom_left = 10
		sb.corner_radius_bottom_right = 10
		sb.border_width_left = 2
		sb.border_width_right = 2
		sb.border_width_top = 2
		sb.border_width_bottom = 2
		if got:
			sb.bg_color = Color(0.12, 0.10, 0.07, 0.95)
			sb.border_color = Color(0.92, 0.76, 0.40, 0.90)
		else:
			sb.bg_color = Color(0.07, 0.08, 0.10, 0.90)
			sb.border_color = Color(0.34, 0.36, 0.42, 0.80)
		card.add_theme_stylebox_override("panel", sb)
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 5)
		card.add_child(vb)
		var lines: Array = []
		if got:
			var t := _make_label(str(e["story"]), 19, Color(1.0, 0.90, 0.58))
			t.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			vb.add_child(t)
			var b := _make_label(str(e["label"]), 15, Color(0.92, 0.94, 0.90))
			b.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			vb.add_child(b)
			var s := _make_label("출처 · " + str(e["hint"]), 13, Color(0.80, 0.72, 0.50))
			s.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			vb.add_child(s)
			lines = [str(e["story"]), str(e["label"]), "출처 · " + str(e["hint"])]
		else:
			var t2 := _make_label("미수집", 19, Color(0.62, 0.64, 0.70))
			t2.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			vb.add_child(t2)
			var h := _make_label("힌트 · " + str(e["hint"]), 15, Color(0.78, 0.82, 0.90))
			h.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			vb.add_child(h)
			lines = ["미수집", "힌트 · " + str(e["hint"])]
		story_codex_list.add_child(card)
		story_codex_entry_texts.append({"story": str(e["story"]), "collected": got, "lines": lines})
	if story_codex_progress_label != null:
		story_codex_progress_label.text = "수집 %d/%d" % [got_n, entries.size()]


func _complete_island_event(ev: Dictionary) -> void:
	if bool(ev.get("completed", false)):
		return
	ev["completed"] = true
	var rw := get_island_event_reward(ev)
	var coins := int(rw.get("coins", 0))
	if coins > 0:
		_spawn_coin_burst(coins, float(ev.get("x", 0.0)), 100.0, "burst")
	var jades := int(rw.get("jades", 0))
	if jades > 0:
		grant_jades(jades)
	var hint: Array = []
	if coins > 0: hint.append("엽전 +%d (바닥)" % coins)
	if jades > 0: hint.append("옥 +%d" % jades)
	var story := str(rw.get("story", ""))
	if story != "":
		var added := grant_story_fragment(story)
		hint.append("이야기 조각: %s%s" % [story, "" if added else " (이미 보유)"])
	var buff := str(rw.get("buff", ""))
	if buff != "":
		apply_explore_buff(buff)
		hint.append("사기 버프 %d초" % int(explore_buff_timer))
	add_banner("%s 완료! %s" % [str(ev.get("label", "섬 고유 이벤트")), " · ".join(PackedStringArray(hint))], 3.2)
	_spawn_particles("spark", float(ev.get("x", 0.0)), 16)
	play_sfx("win")
	_autosave("island_event_%s" % str(ev.get("id", "")))


func get_exploration_band(absx: float) -> int:
	var cfg: Dictionary = balance.data.get("exploration_events", {})
	var start := float(cfg.get("outer_start_abs_x", 6500.0))
	var span := maxf(1.0, float(cfg.get("band_span", 6500.0)))
	var mults: Array = cfg.get("reward_mult_by_band", [1.0, 1.35, 1.75, 2.2])
	if absx <= start:
		return 0
	return clampi(int((absx - start) / span), 0, mults.size() - 1)


func get_exploration_reward_mult(px: float) -> float:
	var cfg: Dictionary = balance.data.get("exploration_events", {})
	var mults: Array = cfg.get("reward_mult_by_band", [1.0, 1.35, 1.75, 2.2])
	return float(mults[clampi(get_exploration_band(absf(px)), 0, mults.size() - 1)])


func get_exploration_event_reward(ev: Dictionary) -> Dictionary:
	var ex := float(ev.get("x", 0.0))
	var band := get_exploration_band(absf(ex))
	var mult := get_exploration_reward_mult(ex)
	# Sprint 18: 목재 보상 제거 — 목재 1은 엽전 1로 환산해 물리 엽전으로 지급
	var coins_raw := float(ev.get("coins_base", 0.0)) + float(ev.get("coins_per_band", 0)) * float(band) + float(ev.get("wood_base", 0)) + float(ev.get("wood_per_band", 0)) * float(band)
	var coins := int(round(coins_raw * mult))
	var jades := int(ev.get("jades_base", 0)) + int(ev.get("jades_per_band", 0)) * band
	var wood := 0
	var talisman := 1 if int(ev.get("talisman_from_band", 99)) <= band else 0
	return {"coins": coins, "jades": jades, "wood": wood, "talisman": talisman, "band": band, "story": str(ev.get("story", "")), "buff": str(ev.get("buff", ""))}


func get_exploration_event_by_id(ev_id: String) -> Dictionary:
	for ev in exploration_events:
		if str(ev.get("id", "")) == ev_id:
			return ev
	return {}


func get_exploration_events_completed_count() -> int:
	var c := 0
	for ev in exploration_events:
		if bool(ev.get("completed", false)):
			c += 1
	return c


func get_exploration_event_guide_text(ev: Dictionary) -> String:
	var rw: Dictionary = get_exploration_event_reward(ev)
	var cost := int(ev.get("cost", 0))
	var parts: Array = []
	if int(rw["coins"]) > 0:
		parts.append("엽전 %d" % int(rw["coins"]))
	if int(rw["jades"]) > 0:
		parts.append("옥 %d" % int(rw["jades"]))
	if int(rw["talisman"]) > 0:
		parts.append("보호 부적 1장")
	if str(rw.get("story", "")) != "":
		parts.append("이야기 조각")
	if str(rw.get("buff", "")) != "":
		parts.append("%d초 사기 버프" % int(balance.get_value("exploration_events", "buff_sec", 20.0)))
	var reward_txt := ", ".join(PackedStringArray(parts))
	if bool(ev.get("completed", false)):
		return "%s — 완료됨" % str(ev.get("label", "탐험 지점"))
	match str(ev.get("kind", "")):
		"ambush":
			if bool(ev.get("triggered", false)):
				return "%s — 매복 도깨비 %d마리 남음 (모두 쓰러뜨리면 보상: %s)" % [str(ev["label"]), int(ev.get("ambush_alive", 0)), reward_txt]
			return "%s — 접근하면 도깨비 매복! 격뗕시 보상: %s (금주 연장)" % [str(ev["label"]), reward_txt]
		"jade_chest":
			return "%s — %d엽전을 바치면 옥 상자를 엽니다 (보상: %s · 깊은 곳일수록 큼) (%d/%d)" % [str(ev["label"]), cost, reward_txt, int(ev.get("coins", 0)), maxi(1, cost)]
		"abandoned_shrine":
			return "%s — %d엽전을 바치면 신사의 축복을 받습니다 (보상: %s)" % [str(ev["label"]), cost, reward_txt]
		"resource_node":
			return "%s — %d엽전으로 자원을 정리합니다 (보상: %s)" % [str(ev["label"]), cost, reward_txt]
		"peddler_camp":
			return "%s — %d엽전 거래 (보상: %s · 깊은 곳일수록 남는 장사)" % [str(ev["label"]), cost, reward_txt]
		"stone_cache":
			return "%s — %d엽전으로 자재를 정리합니다 (보상: %s · 자재를 엽전으로 환산)" % [str(ev["label"]), cost, reward_txt]
		"story_cache":
			return "%s — %d엽전으로 이야기를 듣습니다 (보상: %s)" % [str(ev["label"]), cost, reward_txt]
	return "%s — %d엽전을 바치면 보상: %s" % [str(ev["label"]), cost, reward_txt]


func _complete_exploration_event(ev: Dictionary) -> void:
	if bool(ev.get("completed", false)):
		return
	ev["completed"] = true
	var rw: Dictionary = get_exploration_event_reward(ev)
	var coins := int(rw.get("coins", 0))
	# Sprint 18: 보상 엽전은 자동 입금하지 않고 이벤트 자리 바닥에 물리 엽전으로 떨어뜨린다
	if coins > 0:
		_spawn_coin_burst(coins, float(ev.get("x", 0.0)), 110.0, "burst")
	var jades := int(rw.get("jades", 0))
	if jades > 0:
		grant_jades(jades)
	if int(rw.get("talisman", 0)) > 0:
		has_protection_talisman = true
	var hint := []
	if coins > 0: hint.append("엽전 +%d (바닥에 떨어짐 — 주워 담으세요)" % coins)
	if jades > 0: hint.append("옥 +%d" % jades)
	if int(rw.get("talisman", 0)) > 0: hint.append("보호 부적 +1")
	var story17 := str(rw.get("story", ""))
	if story17 != "":
		var story_new := grant_story_fragment(story17)
		hint.append("이야기 조각: %s%s" % [story17, "" if story_new else " (이미 보유)"])
	var buff17 := str(rw.get("buff", ""))
	if buff17 != "":
		apply_explore_buff(buff17)
		hint.append("사기 버프 %d초" % int(explore_buff_timer))
	add_banner("%s 완료! %s" % [str(ev.get("label", "탐험 지점")), " · ".join(PackedStringArray(hint))], 3.2)
	_spawn_particles("spark", float(ev.get("x", 0.0)), 16)
	play_sfx("win")
	_autosave("explore_%s" % str(ev.get("id", "")))


func _trigger_exploration_ambush(ev: Dictionary) -> void:
	if bool(ev.get("triggered", false)) or bool(ev.get("completed", false)):
		return
	ev["triggered"] = true
	var band := get_exploration_band(absf(float(ev.get("x", 0.0))))
	var n := int(ev.get("ambush_base", 0)) + int(ev.get("ambush_per_band", 0)) * band
	n = maxi(1, n)
	ev["ambush_alive"] = n
	var ex := float(ev.get("x", 0.0))
	for k in range(n):
		var v_id := "swift" if (k % 3 == 2 and day >= 2) else "normal"
		_spawn_dokkaebi(-1 if ex < 0.0 else 1, v_id, "big")
		if dokkaebis.is_empty():
			continue
		var e: Dictionary = dokkaebis[dokkaebis.size() - 1]
		var off := float(k - (n - 1) * 0.5) * 36.0
		e["x"] = clampf(ex + off + 90.0 * signf(-ex if ex != 0.0 else 1.0), world_min_x + 60.0, world_max_x - 60.0)
		e["ambush_id"] = str(ev.get("id", ""))
		e["ambush_home_x"] = ex
		e["seal_guard"] = true
		night_dokkaebi_spawned += 1
	add_banner("매복! %s — 도깨비 %d마리! 모두 쓰러뜨리면 보상을 얻습니다" % [str(ev.get("label", "")), n], 3.2)
	play_sfx("alert")


func _on_ambush_dokkaebi_killed(ev_id: String) -> void:
	var ev := get_exploration_event_by_id(ev_id)
	if ev.is_empty() or bool(ev.get("completed", false)):
		return
	ev["ambush_alive"] = maxi(0, int(ev.get("ambush_alive", 1)) - 1)
	if int(ev["ambush_alive"]) <= 0:
		_complete_exploration_event(ev)


func get_small_gate_index(side: int) -> int:
	for i in range(small_gates.size()):
		if int(small_gates[i].get("side", 0)) == int(signf(float(side))):
			return i
	return -1


func get_small_gate(side: int) -> Dictionary:
	var idx := get_small_gate_index(side)
	return small_gates[idx] if idx != -1 else {}


func get_big_gate_activation_day() -> int:
	var first_bm := int(balance.get_value("blood_moon", "first_day", 5))
	var off := int(balance.get_value("small_gates", "big_gate_activation_day_offset", 1))
	return first_bm + off


func is_big_gate_active(for_day: int = -1) -> bool:
	var d := day if for_day < 0 else for_day
	return d >= get_big_gate_activation_day()


func get_gate_mission_text() -> String:
	# 유저 모드 안내 — 좌표·디버그 없이 활성화 시점과 미션 기한을 알린다
	var act_day := get_big_gate_activation_day()
	var rw_coins := int(balance.get_value("small_gates", "reward_coins", 6))
	var rw_jade := int(balance.get_value("small_gates", "reward_jade", 1))
	var alive := 0
	for g in small_gates:
		if not bool(g.get("destroyed", false)):
			alive += 1
	if alive <= 0:
		if is_big_gate_active():
			return "큰 귀문이 열려 있습니다 — 작은 귀문 2곳은 봉쇄 완료"
		return "작은 귀문 2곳 봉쇄 완료 — %d일차 밤부터 큰 귀문만 열립니다" % act_day
	if day < act_day:
		return "작은 귀문 %d곳 — %d일차 밤부터 큰 귀문이 열립니다. 그 전에 부수면 보상(엽전 %d·옥 %d)과 함께 그 방향 압박이 줄어듭니다" % [alive, act_day, rw_coins, rw_jade]
	return "큰 귀문 활성화! 작은 귀문이 남은 방향은 두 귀문에서 동시에 도깨비가 쏟아집니다"


func get_small_gate_guide_text(gate: Dictionary) -> String:
	if gate.is_empty():
		return ""
	if bool(gate.get("destroyed", false)):
		return "작은 귀문 (봉쇄됨) — 이 방향의 압박이 줄었습니다"
	var guards := 0
	for e in dokkaebis:
		if int(e.get("gate_guard_side", 0)) == int(gate.get("side", 0)):
			guards += 1
	var rw_coins := int(balance.get_value("small_gates", "reward_coins", 6))
	var rw_jade := int(balance.get_value("small_gates", "reward_jade", 1))
	var act_day := get_big_gate_activation_day()
	var deadline := "%d일차 밤 이전" % act_day if day < act_day else "큰 귀문 활성화됨"
	return "작은 귀문 — 체력 %d/%d · 수비 도깨비 %d마리\n낮에 무관을 보내 부수세요 ([상황 버튼: 무관 출동]) — 보상 엽전 %d·옥 %d, 이 방향 압박 감소\n미션 기한: %s (그 뒤에는 큰 귀문과 동시에 스폰)" % [int(gate.get("hp", 0.0)), int(gate.get("max_hp", 0.0)), guards, rw_coins, rw_jade, deadline]


func damage_small_gate(gate_idx: int, dmg: float) -> bool:
	# 1차 작은 귀문: 낮에만 공격해 부술 수 있는 미션 목표
	if gate_idx < 0 or gate_idx >= small_gates.size():
		return false
	var g: Dictionary = small_gates[gate_idx]
	if bool(g.get("destroyed", false)):
		return false
	if phase != Phase.DAY:
		return false
	g["hp"] = maxf(0.0, float(g["hp"]) - dmg)
	if float(g["hp"]) > 0.0:
		return false
	g["destroyed"] = true
	var side := int(g.get("side", -1))
	if squad_target_small_side == side:
		squad_order_active = false
		squad_target_small_side = 0
	var rcfg: Dictionary = balance.data.get("small_gates", {})
	var rw_coins := int(rcfg.get("reward_coins", 6))
	var rw_jade := int(rcfg.get("reward_jade", 1))
	# Sprint 18: 보상 엽전은 바닥에 물리 엽전으로 떨어뜨린다
	_spawn_coin_burst(rw_coins, float(g.get("x", 0.0)), 100.0, "burst")
	if rw_jade > 0:
		grant_jades(rw_jade)
	_remove_small_gate_guards(side)
	_spawn_particles("fire", float(g.get("x", 0.0)), 18)
	add_banner("작은 귀문 파괴! %s 방향 압박 감소 — 보상 엽전 %d닢(바닥) · 옥 +%d" % ["서쪽" if side < 0 else "동쪽", rw_coins, rw_jade], 3.5)
	play_sfx("win")
	_autosave("small_gate_destroyed_%s" % str(g.get("id", "")))
	return true


func command_squad_attack_small_gate(side: int) -> bool:
	var idx := get_small_gate_index(side)
	if idx == -1 or bool(small_gates[idx].get("destroyed", false)):
		return false
	if count_units(Job.OFFICER) <= 0:
		return false
	if phase != Phase.DAY:
		return false
	squad_target_portal_idx = -1
	squad_target_small_side = int(signf(float(side)))
	squad_order_active = true
	_reset_gate_march_state()
	return true


func _find_melee_unit_target(x_pos: float, reach: float) -> int:
	# Sprint 32 (41번): 도깨비 근접 공격 대상 — 방랑자 제외한 거주민(백성·활잡이·목수·농민·무관). 쓰러진 무관은 제외
	var best := -1
	var best_d := reach
	for i in range(units.size()):
		var job := int(units[i]["job"])
		if job == Job.VAGRANT:
			continue
		if job == Job.OFFICER and bool(units[i].get("downed", false)):
			continue
		var dd := absf(float(units[i]["x"]) - x_pos)
		if dd <= best_d:
			best_d = dd
			best = i
	return best


func _melee_unit_target_cached(x_pos: float, reach: float) -> int:
	# Sprint 32 (41번): 성능 — 돌진 표적 캐시(_dash_unit_x: 방랑자·쓰러진 무관 제외)를 그대로 재사용해 근접 대상을 찾는다
	if _dash_unit_dirty:
		_rebuild_dash_unit_cache()
	var best := -1
	var best_d := reach
	for i in range(_dash_unit_x.size()):
		var dd := absf(_dash_unit_x[i] - x_pos)
		if dd <= best_d:
			best_d = dd
			best = _dash_unit_idx[i]
	return best


func _update_gate_guard(e: Dictionary, delta: float, base_spd: float) -> void:
	# 수비 도깨비: 작은 귀문 곁을 지키다가 세자·무관·거주민이 가까이 오면 달려들어 공격
	# Sprint 32 (41번): ① 무관을 쫓을 때 공격 분기가 없어 26px 앞에서 멈춰 서서 아무것도 안 하던 버그 수정 ② 거주민도 표적에 포함
	var gside := int(e.get("gate_guard_side", 0))
	var g := get_small_gate(gside)
	if g.is_empty() or bool(g.get("destroyed", false)):
		e["hp"] = 0.0
		return
	var aggro := float(balance.get_value("small_gates", "guard_aggro_radius", 230.0))
	var home_x := float(e.get("gate_home_x", e["x"]))
	var cd := float(balance.get_value("dokkaebi", "attack_cooldown_sec", 1.1)) * float(e.get("cd_mult", 1.0))
	e["attack_timer"] = maxf(0.0, float(e["attack_timer"]) - delta)
	var ex := float(e["x"])
	var chase_x := home_x
	var chase_kind := ""
	var chase_unit := -1
	if absf(king_x - home_x) <= aggro:
		chase_x = king_x
		chase_kind = "king"
	else:
		var off_i := _find_closest_unit_in_range(home_x, aggro, Job.OFFICER)
		if off_i != -1 and not bool(units[off_i].get("downed", false)):
			chase_x = float(units[off_i]["x"])
			chase_kind = "unit"
			chase_unit = off_i
		else:
			var any_i := _find_melee_unit_target(home_x, aggro)
			if any_i != -1:
				chase_x = float(units[any_i]["x"])
				chase_kind = "unit"
				chase_unit = any_i
	if chase_kind != "":
		# Sprint 32 (41번): 한 틱 이동(약 14px)을 감안해 30px 안이면 멈춰 서서 공격한다(26px 고정은 움직이는 무관을 영영 못 때렸다)
		if absf(ex - chase_x) > 30.0:
			e["x"] = move_toward(ex, chase_x, base_spd * float(e.get("speed_mult", 1.0)) * 0.72 * delta)
		elif float(e["attack_timer"]) <= 0.0:
			e["attack_timer"] = cd
			if chase_kind == "king":
				if absf(ex - king_x) <= 36.0:
					damage_king(str(e.get("variant", "normal")))
			elif chase_unit >= 0 and chase_unit < units.size():
				_dokkaebi_hit_unit(chase_unit, e)
	else:
		e["x"] = move_toward(ex, home_x, base_spd * 0.6 * delta)


func _first_encounter_cfg() -> Dictionary:
	var sg_cfg: Variant = balance.data.get("small_gates", {})
	if sg_cfg is Dictionary and (sg_cfg as Dictionary).get("first_encounter", {}) is Dictionary:
		return (sg_cfg as Dictionary).get("first_encounter", {})
	return {}


func _update_first_gate_encounters() -> void:
	# Sprint 32 (41번): 처음 귀문을 보았을 때(세자가 trigger_radius 안에 들어옴) 귀문마다 1회, 약한 도깨비 소수(기본 2마리)가 나온다.
	#  기존의 '큰 귀문을 부순 뒤 보복 웨이브'(damage_portal → _trigger_counter_wave)는 그대로 유지한다.
	if phase != Phase.DAY:
		return
	var cfg := _first_encounter_cfg()
	if not bool(cfg.get("enabled", true)):
		return
	var radius := float(cfg.get("trigger_radius", 420.0))
	var count := maxi(1, int(cfg.get("count", 2)))
	var spread := float(cfg.get("spawn_spread", 18.0))
	var variant := str(cfg.get("variant", "weak"))
	for gi in range(small_gates.size()):
		var g: Dictionary = small_gates[gi]
		if bool(g.get("destroyed", false)) or bool(g.get("encounter_done", false)):
			continue
		var gx := float(g["x"])
		if absf(king_x - gx) > radius:
			continue
		g["encounter_done"] = true
		var side := int(g.get("side", -1))
		for k in range(count):
			_spawn_dokkaebi(side, variant, "small")
			if dokkaebis.is_empty():
				continue
			var e: Dictionary = dokkaebis[dokkaebis.size() - 1]
			e["x"] = gx + (float(k) - float(count - 1) * 0.5) * spread
			e["first_encounter"] = true
			e["attack_timer"] = 0.5 + 0.35 * float(k)
		_spawn_particles("spark", gx, 10)
		add_banner(str(cfg.get("banner", "첫 귀문에서 약한 도깨비가 나옵니다!")), 3.0)
		play_sfx("alert")
		_autosave("first_gate_encounter_%s" % str(g.get("id", "")))


func _find_closest_unit_in_range(x_pos: float, max_dist: float, job_filter: int) -> int:
	var best := -1
	var best_d := max_dist
	for i in range(units.size()):
		if int(units[i]["job"]) == job_filter:
			var dd := absf(float(units[i]["x"]) - x_pos)
			if dd <= best_d:
				best_d = dd
				best = i
	return best


func _ensure_small_gate_guards() -> void:
	var sg_cfg: Dictionary = balance.data.get("small_gates", {})
	var guard_cnt := int(sg_cfg.get("guard_count", 2))
	var hp_mult := float(sg_cfg.get("guard_hp_mult", 0.8))
	var home_off := float(sg_cfg.get("guard_home_offset", 55.0))
	for gi in range(small_gates.size()):
		var g: Dictionary = small_gates[gi]
		if bool(g.get("destroyed", false)):
			continue
		var side := int(g.get("side", -1))
		var alive := 0
		for e in dokkaebis:
			if int(e.get("gate_guard_side", 0)) == side:
				alive += 1
		if alive >= guard_cnt:
			continue
		for k in range(guard_cnt - alive):
			_spawn_dokkaebi(side, "normal", "small")
			if dokkaebis.is_empty():
				continue
			var e2: Dictionary = dokkaebis[dokkaebis.size() - 1]
			var hx := float(g.get("x", 0.0)) + (float(k) - float(guard_cnt - 1) * 0.5) * home_off * 2.0
			e2["x"] = hx
			e2["gate_guard_side"] = side
			e2["gate_home_x"] = hx
			e2["role"] = "gate_guard"
			e2["hp"] = float(e2["hp"]) * hp_mult
			e2["max_hp"] = float(e2["hp"])
			e2["bribe_immune"] = true
			# 수비 도깨비는 밤 웨이브 수에 넣지 않는다
			night_dokkaebi_spawned = maxi(0, night_dokkaebi_spawned - 1)


func _remove_small_gate_guards(side: int) -> void:
	for i in range(dokkaebis.size() - 1, -1, -1):
		if int(dokkaebis[i].get("gate_guard_side", 0)) == int(signf(float(side))):
			dokkaebis.remove_at(i)


func pick_spawn_gate(side: int) -> String:
	# 초반: 작은 귀문. 큰 귀문 활성화 후: 작은 귀문이 남아 있으면 두 귀문에서 교대로 동시 스폰
	var g := get_small_gate(side)
	var small_alive := not g.is_empty() and not bool(g.get("destroyed", false))
	if not small_alive:
		return "big"
	if not is_big_gate_active():
		return "small"
	var cnt := int(gate_spawn_toggle.get(side, 0))
	gate_spawn_toggle[side] = cnt + 1
	return "small" if cnt % 2 == 0 else "big"


func get_campfire_max_alive() -> int:
	return int(campfire_wildlife_cfg.get("max_alive", 2))


func get_campfire_respawn_interval() -> float:
	var base := float(campfire_wildlife_cfg.get("respawn_sec", 30.0))
	if is_winter():
		base *= float(campfire_wildlife_cfg.get("winter_respawn_mult", 1.5))
	return base


func get_campfire_wildlife_count() -> int:
	var c := 0
	var cx := float(campfire_wildlife_cfg.get("x", town_center.get("x", 0.0)))
	var rad := float(campfire_wildlife_cfg.get("radius", 380.0))
	for w in wildlife:
		if str(w.get("zone", "")) == "campfire" and absf(float(w["x"]) - cx) <= rad + 40.0:
			c += 1
	return c


func _spawn_campfire_wildlife() -> void:
	var cfg := campfire_wildlife_cfg
	var cx := float(cfg.get("x", town_center.get("x", 0.0)))
	var rad := float(cfg.get("radius", 380.0))
	var kinds: Array = cfg.get("kinds", [{"kind": "rabbit", "weight": 3}, {"kind": "deer", "weight": 1}])
	var total_w := 0
	for kc in kinds:
		total_w += int(kc.get("weight", 1))
	var roll := (total_wildlife_hunted + int(cycle_index_campfire) + 1) % maxi(1, total_w)
	cycle_index_campfire += 1
	var acc := 0
	var kind := "rabbit"
	for kc in kinds:
		acc += int(kc.get("weight", 1))
		if roll < acc:
			kind = str(kc.get("kind", "rabbit"))
			break
	var slot := get_campfire_wildlife_count()
	var off := (140.0 + float((cycle_index_campfire * 97) % 160)) * (1.0 if slot % 2 == 0 else -1.0)
	off = clampf(off, -rad * 0.85, rad * 0.85)
	_spawn_wildlife(kind, clampf(cx + off, world_min_x + 120.0, world_max_x - 120.0))
	var w: Dictionary = wildlife[wildlife.size() - 1]
	w["zone"] = "campfire"
	w["flee_timer"] = 0.0
	w["flee_dir"] = 1.0


func get_campfire_expected_coins_per_min() -> float:
	# 이론적 최대 기대 수입/분 (상한 유지 · 리스폰 간격 기준, 도망/이동 시간 제외)
	var cfg := campfire_wildlife_cfg
	if cfg.is_empty():
		return 0.0
	var kinds: Array = cfg.get("kinds", [])
	var total_w := 0.0
	var avg_reward := 0.0
	for kc in kinds:
		var w := float(kc.get("weight", 1))
		var kind := str(kc.get("kind", "rabbit"))
		var r := int(balance.get_value("units", "deer_income", 3)) if kind == "deer" else int(balance.get_value("units", "rabbit_income", 1))
		total_w += w
		avg_reward += w * float(r)
	if total_w <= 0.0:
		return 0.0
	avg_reward /= total_w
	return (60.0 / maxf(1.0, get_campfire_respawn_interval())) * avg_reward


func get_culling_stats(view_center_x: float = 0.0, half_width: float = 780.0) -> Dictionary:
	# 화면 밖 그리기 생략(컬링) 대상 수 비교 — 성능 보고/테스트용
	var margin := 140.0
	var vl := view_center_x - half_width - margin
	var vr := view_center_x + half_width + margin
	var stats := {"trees_total": trees.size(), "trees_visible": 0,
		"events_total": exploration_events.size(), "events_visible": 0,
		"jade_chests_total": jade_chests.size(), "jade_chests_visible": 0,
		"signposts_total": signposts.size(), "signposts_visible": 0,
		"stamina_total": stamina_spots.size(), "stamina_visible": 0,
		"portals_total": portals.size() + small_gates.size(), "portals_visible": 0,
		"landmarks_total": landmarks.size(), "landmarks_visible": 0}
	for t in trees:
		if bool(t.get("alive", true)) and float(t["x"]) >= vl and float(t["x"]) <= vr:
			stats["trees_visible"] += 1
	for ev in exploration_events:
		if float(ev["x"]) >= vl and float(ev["x"]) <= vr:
			stats["events_visible"] += 1
	for jc in jade_chests:
		if float(jc["x"]) >= vl and float(jc["x"]) <= vr:
			stats["jade_chests_visible"] += 1
	for sp in signposts:
		if float(sp["x"]) >= vl and float(sp["x"]) <= vr:
			stats["signposts_visible"] += 1
	for st in stamina_spots:
		if float(st["x"]) >= vl and float(st["x"]) <= vr:
			stats["stamina_visible"] += 1
	for p in portals:
		if float(p["x"]) >= vl and float(p["x"]) <= vr:
			stats["portals_visible"] += 1
	for g in small_gates:
		if float(g["x"]) >= vl and float(g["x"]) <= vr:
			stats["portals_visible"] += 1
	for lm in landmarks:
		if float(lm["x"]) >= vl and float(lm["x"]) <= vr:
			stats["landmarks_visible"] += 1
	return stats


func _is_in_draw_view(x: float, margin: float = 140.0) -> bool:
	var cam_x: float = cam.position.x if cam != null else king_x
	return x >= cam_x - 780.0 - margin and x <= cam_x + 780.0 + margin


func get_layout_points() -> Array[Dictionary]:
	# 건물 · 상호작용 지점 전수 목록 (간격 검사용). 같은 자리에 결합된 약수터(랜드마크+쉼터)는 하나로 센다.
	var pts: Array[Dictionary] = []
	var seen_x: Dictionary = {}
	var add_pt := func(pname: String, px: float, kind: String = "poi") -> void:
		var key := int(round(px))
		if seen_x.has(key):
			var idx := int(seen_x[key])
			pts[idx]["name"] = str(pts[idx]["name"]) + " + " + pname
			return
		seen_x[key] = pts.size()
		pts.append({"name": pname, "x": px, "kind": kind})
	add_pt.call("본진", float(town_center.get("x", 0.0)), "building")
	add_pt.call("호조 금고", vault_x, "building")
	add_pt.call("탈것 마구간", mount_stable_x, "building")
	for w0 in walls:
		add_pt.call(str(w0["id"]), float(w0["x"]), "wall")
	for t0 in towers:
		add_pt.call(str(t0["id"]), float(t0["x"]), "tower")
	for sh0 in shops:
		add_pt.call(str(sh0["id"]), float(sh0["x"]), "shop")
	for i0 in range(farm_plots.size()):
		add_pt.call("farm_%d" % i0, float(farm_plots[i0]["x"]), "farm")
	for i0 in range(fire_carts.size()):
		add_pt.call(str(fire_carts[i0]["id"]), float(fire_carts[i0]["x"]), "fire_cart")
	add_pt.call("고목", float(hidden_tree.get("x", 0.0)), "poi")
	add_pt.call("성황당", float(hidden_shrine.get("x", 0.0)), "poi")
	add_pt.call("주사위", float(dice_board.get("x", 0.0)), "poi")
	add_pt.call("보부상", float(peddler.get("x", 0.0)), "poi")
	add_pt.call("조선소", float(shipyard.get("x", 0.0)), "poi")
	for ms0 in _mount_sites_runtime:
		add_pt.call("탈것_" + str(ms0["id"]), float(ms0["x"]), "poi")
	for sp0 in signposts:
		add_pt.call(str(sp0["id"]), float(sp0["x"]), "poi")
	for lm0 in landmarks:
		add_pt.call("랜드마크_" + str(lm0["id"]), float(lm0["x"]), "poi")
	for op0 in outposts:
		add_pt.call(str(op0["id"]), float(op0["x"]), "poi")
	if not companion_site.is_empty():
		add_pt.call("삽살개", float(companion_site["x"]), "poi")
	for jc0 in jade_chests:
		add_pt.call("보석상자_" + str(jc0["id"]), float(jc0["x"]), "poi")
	if not island_jade_site.is_empty():
		add_pt.call("섬옥획득처_" + str(island_jade_site["id"]), float(island_jade_site["x"]), "poi")
	for iev0 in island_events:
		add_pt.call(str(iev0["id"]), float(iev0["x"]), "poi")
	if not quarry.is_empty():
		add_pt.call("채석장", float(quarry["x"]), "poi")
	if not hermit.is_empty():
		add_pt.call("은둔자", float(hermit["x"]), "poi")
	for st1 in stone_statues:
		add_pt.call(str(st1["label"]), float(st1["x"]), "poi")
	for f0 in forests:
		add_pt.call(str(f0["label"]) + " 중심", float(f0["x"]), "forest")
		add_pt.call(str(f0["label"]) + " 팻말", float(f0.get("sign_x", f0["x"])), "poi")
	for hg0 in hunting_grounds:
		add_pt.call(str(hg0["name"]) + " 캠프", float(hg0["camp_x"]), "poi")
	for sp1 in stamina_spots:
		add_pt.call(str(sp1["label"]), float(sp1["x"]), "poi")
	for p0 in portals:
		add_pt.call(str(p0["id"]), float(p0["x"]), "portal")
	for g0 in small_gates:
		add_pt.call(str(g0["id"]), float(g0["x"]), "portal")
	for ev0 in exploration_events:
		add_pt.call(str(ev0["id"]), float(ev0["x"]), "event")
	return pts


func _init_dev_mode_from_url() -> void:
	# ?dev=1 로 개발자 모드 시작 (웹 빌드)
	if OS.has_feature("web"):
		var v := str(JavaScriptBridge.eval("new URLSearchParams(window.location.search).get('dev') || ''", true))
		if v == "1" or v == "true":
			dev_mode_from_url = true
			debug_mode = true


func user_mode_text(t: String) -> String:
	# 유저 모드: 좌표(px, x=)·힌트 번호·디버그 안내 문구를 숨긴다
	if debug_mode or t == "":
		return t
	var rx := RegEx.new()
	rx.compile("\\[힌트 \\d+/\\d+\\] ")
	var out := rx.sub(t, "", true)
	rx.compile("\\s*\\([^)]*px[^)]*\\)")
	out = rx.sub(out, "", true)
	rx.compile("\\s*\\d+px\\s*[◀▶]?")
	out = rx.sub(out, "", true)
	rx.compile("\\s*x ?= ?-?\\d+(\\.\\d+)?")
	out = rx.sub(out, "", true)
	rx.compile("\\s*디버그[^·\\n]*")
	out = rx.sub(out, "", true)
	rx.compile("\\s{2,}")
	out = rx.sub(out, " ", true)
	return out.strip_edges()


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


func _create_jade_icon_texture() -> ImageTexture:
	# 24x24 pixel-art jade gem (옥)
	var img := Image.create(24, 24, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in range(24):
		for x in range(24):
			var dx := absf(float(x) - 11.5)
			var dy := absf(float(y) - 11.5)
			var d := dx + dy * 0.9
			if d <= 10.5:
				if d > 8.8:
					img.set_pixel(x, y, Color(0.10, 0.42, 0.32))
				elif x < 12 and y < 12:
					img.set_pixel(x, y, Color(0.72, 1.0, 0.86))
				elif d < 4.5:
					img.set_pixel(x, y, Color(0.42, 0.92, 0.68))
				else:
					img.set_pixel(x, y, Color(0.20, 0.74, 0.52))
	return ImageTexture.create_from_image(img)


func _setup_camera_and_hud() -> void:
	ThemeDB.fallback_font = KOREAN_FONT
	cam = Camera2D.new()
	cam.position = Vector2(king_x, 360.0)
	add_child(cam)

	hud_layer = CanvasLayer.new()
	add_child(hud_layer)

	# Top-left HUD backdrop for high contrast
	hud_top_bg = ColorRect.new()
	hud_top_bg.position = Vector2(12, 10)
	hud_top_bg.size = Vector2(830, 120)
	hud_top_bg.color = Color(0.06, 0.07, 0.10, 0.62)
	hud_top_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(hud_top_bg)

	hud_label = Label.new()
	hud_label.position = Vector2(22, 16)
	hud_label.add_theme_font_override("font", KOREAN_FONT)
	hud_label.add_theme_font_size_override("font_size", 19)
	hud_label.add_theme_color_override("font_color", Color(1.0, 0.96, 0.86))
	hud_layer.add_child(hud_label)

	status_label = Label.new()
	status_label.position = Vector2(22, 94)
	status_label.add_theme_font_override("font", KOREAN_FONT)
	status_label.add_theme_font_size_override("font_size", 14)
	status_label.add_theme_color_override("font_color", Color(0.88, 0.90, 0.94))
	hud_layer.add_child(status_label)

	# Sprint 22: 남은 직업 백성 수 + 현재 캠페인 단계 (좌상단 HUD 패널 안 · 유저 모드에서도 항상 표시)
	job_hud_label = Label.new()
	job_hud_label.position = Vector2(22, 45)
	job_hud_label.size = Vector2(800, 24)
	job_hud_label.add_theme_font_override("font", KOREAN_FONT)
	job_hud_label.add_theme_font_size_override("font_size", 16)
	job_hud_label.add_theme_color_override("font_color", Color(0.96, 0.93, 0.84))
	job_hud_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(job_hud_label)
	stage_hud_label = Label.new()
	stage_hud_label.position = Vector2(22, 70)
	stage_hud_label.size = Vector2(800, 22)
	stage_hud_label.add_theme_font_override("font", KOREAN_FONT)
	stage_hud_label.add_theme_font_size_override("font_size", 14)
	stage_hud_label.add_theme_color_override("font_color", Color(0.98, 0.84, 0.54))
	stage_hud_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(stage_hud_label)

	# Clear onboarding goal & controls hint (center-top)
	guide_label = Label.new()
	guide_label.position = Vector2(360, 134)
	guide_label.size = Vector2(760, 46)
	guide_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	guide_label.add_theme_font_override("font", KOREAN_FONT)
	guide_label.add_theme_font_size_override("font_size", 18)
	guide_label.add_theme_color_override("font_color", Color(1.0, 0.94, 0.72))
	guide_label.add_theme_color_override("font_outline_color", Color(0.08, 0.06, 0.04, 0.9))
	guide_label.add_theme_constant_override("outline_size", 4)
	hud_layer.add_child(guide_label)

	banner_panel = Panel.new()
	banner_panel.name = "EventBannerPanel"
	banner_panel.position = Vector2(240, EVENT_STACK_TOP)
	banner_panel.size = Vector2(800, 58)
	banner_panel.add_theme_stylebox_override("panel", _make_event_panel_style(EVENT_PANEL_BORDER, EVENT_BANNER_PAD_X, EVENT_BANNER_PAD_Y))
	banner_panel.visible = false
	banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(banner_panel)

	banner_label = Label.new()
	banner_label.position = Vector2(360, 184)
	banner_label.size = Vector2(760, 38)
	banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_label.add_theme_font_override("font", KOREAN_FONT)
	banner_label.add_theme_font_size_override("font_size", EVENT_BANNER_FONT)
	banner_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.45))
	banner_label.add_theme_color_override("font_outline_color", Color(0.08, 0.06, 0.04, 0.9))
	banner_label.add_theme_constant_override("outline_size", 4)
	banner_label.add_theme_constant_override("line_spacing", EVENT_BANNER_LINE_SPACING)
	banner_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	banner_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(banner_label)

	# Sprint 22: 어보 낙하/탈취 경고·추격 거리·귀문까지 남은 시간 (조건 충족 시 표시)
	seal_alert_label = Label.new()
	seal_alert_label.position = Vector2(190, 232)
	seal_alert_label.size = Vector2(900, 44)
	seal_alert_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seal_alert_label.add_theme_font_override("font", KOREAN_FONT)
	seal_alert_label.add_theme_font_size_override("font_size", 20)
	seal_alert_label.add_theme_color_override("font_color", Color(1.0, 0.44, 0.36))
	seal_alert_label.add_theme_color_override("font_outline_color", Color(0.06, 0.04, 0.04, 0.95))
	seal_alert_label.add_theme_constant_override("outline_size", 6)
	seal_alert_label.visible = false
	seal_alert_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(seal_alert_label)

	# Sprint 23: 밤 보상 풀 누적 표시
	pool_label = Label.new()
	pool_label.position = Vector2(16, 232)
	pool_label.size = Vector2(760, 24)
	pool_label.add_theme_font_override("font", KOREAN_FONT)
	pool_label.add_theme_font_size_override("font_size", 16)
	pool_label.add_theme_color_override("font_color", Color(1.0, 0.90, 0.52))
	pool_label.add_theme_color_override("font_outline_color", Color(0.08, 0.06, 0.04, 0.92))
	pool_label.add_theme_constant_override("outline_size", 4)
	pool_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(pool_label)

	# Sprint 29 (29): 적시 알림 — 한 번에 한 줄만, 우선순위 높은 알림이 낮은 알림을 선점한다
	notify_panel = Panel.new()
	notify_panel.name = "EventNotifyPanel"
	notify_panel.position = Vector2(240, EVENT_STACK_TOP)
	notify_panel.size = Vector2(800, 50)
	notify_panel.add_theme_stylebox_override("panel", _make_event_panel_style(EVENT_NOTIFY_BORDER, EVENT_NOTIFY_PAD_X, EVENT_NOTIFY_PAD_Y))
	notify_panel.visible = false
	notify_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(notify_panel)
	notify_label = Label.new()
	notify_label.position = Vector2(190, 228)
	notify_label.size = Vector2(900, 34)
	notify_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	notify_label.add_theme_font_override("font", KOREAN_FONT)
	notify_label.add_theme_font_size_override("font_size", EVENT_NOTIFY_FONT)
	notify_label.add_theme_color_override("font_color", Color(1.0, 0.95, 0.74))
	notify_label.add_theme_color_override("font_outline_color", Color(0.07, 0.05, 0.04, 0.94))
	notify_label.add_theme_constant_override("outline_size", 5)
	notify_label.add_theme_constant_override("line_spacing", EVENT_NOTIFY_LINE_SPACING)
	notify_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notify_label.visible = false
	notify_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(notify_label)
	# Sprint 36A + v4: 이벤트 메시지 패널 양끝 등불 장식 (활성 패널의 좌우 끝에 금빛 등불)
	event_decor = PanelLanternDecor.new()
	event_decor.name = "EventPanelLanterns"
	event_decor.position = Vector2.ZERO
	event_decor.size = Vector2(1280, 720)
	event_decor.visible = false
	hud_layer.add_child(event_decor)

	# Sprint 23: 히든피스 발견/효과/힌트 표시
	hidden_hud_label = Label.new()
	hidden_hud_label.position = Vector2(16, 258)
	hidden_hud_label.size = Vector2(900, 44)
	hidden_hud_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hidden_hud_label.add_theme_font_override("font", KOREAN_FONT)
	hidden_hud_label.add_theme_font_size_override("font_size", 14)
	hidden_hud_label.add_theme_color_override("font_color", Color(0.78, 0.96, 0.84))
	hidden_hud_label.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.06, 0.92))
	hidden_hud_label.add_theme_constant_override("outline_size", 4)
	hidden_hud_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(hidden_hud_label)

	# Sprint 23: 엽전 드롭 제스처 — 떨어뜨린 개수·남은 주머니 표시 (드롭 버튼 위)
	drop_gesture_label = Label.new()
	drop_gesture_label.anchor_left = 1.0
	drop_gesture_label.anchor_right = 1.0
	drop_gesture_label.anchor_top = 1.0
	drop_gesture_label.anchor_bottom = 1.0
	drop_gesture_label.offset_left = -430.0
	drop_gesture_label.offset_right = -24.0
	drop_gesture_label.offset_top = -156.0
	drop_gesture_label.offset_bottom = -126.0
	drop_gesture_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	drop_gesture_label.add_theme_font_override("font", KOREAN_FONT)
	drop_gesture_label.add_theme_font_size_override("font_size", 16)
	drop_gesture_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.46))
	drop_gesture_label.add_theme_color_override("font_outline_color", Color(0.06, 0.05, 0.04, 0.95))
	drop_gesture_label.add_theme_constant_override("outline_size", 4)
	drop_gesture_label.visible = false
	drop_gesture_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(drop_gesture_label)

	# Sprint 24: 12) 엽전 주머니 UI — 평소에는 숨고 동전이 오갈 때만 오른쪽에 그래픽으로 나타난다
	pouch_canvas = CoinPouchCanvas.new()
	pouch_canvas.main_node = self
	pouch_canvas.font = KOREAN_FONT
	pouch_canvas.anchor_left = 1.0
	pouch_canvas.anchor_right = 1.0
	pouch_canvas.offset_left = -212.0
	pouch_canvas.offset_right = -16.0
	pouch_canvas.offset_top = 298.0
	pouch_canvas.offset_bottom = 550.0
	pouch_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pouch_canvas.visible = false
	hud_layer.add_child(pouch_canvas)

	# 평소 상시 표시: 옥(보석) 수 + 석재 기술 (엽전은 주머니가 나올 때만 표시)
	jade_panel = Panel.new()
	jade_panel.anchor_left = 1.0
	jade_panel.anchor_right = 1.0
	jade_panel.offset_left = -210
	jade_panel.offset_right = -16
	jade_panel.offset_top = 12
	jade_panel.offset_bottom = 86
	var csb := StyleBoxFlat.new()
	csb.bg_color = Color(0.08, 0.11, 0.09, 0.85)
	csb.border_width_left = 2
	csb.border_width_right = 2
	csb.border_width_top = 2
	csb.border_width_bottom = 2
	csb.border_color = Color(0.56, 0.86, 0.70)
	csb.corner_radius_top_left = 12
	csb.corner_radius_top_right = 12
	csb.corner_radius_bottom_left = 12
	csb.corner_radius_bottom_right = 12
	jade_panel.add_theme_stylebox_override("panel", csb)
	jade_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(jade_panel)

	# Sprint 18: 이동 속도 단계 · 탈것 지구력 HUD (화면 하단 중앙)
	speed_label = Label.new()
	speed_label.anchor_left = 0.5
	speed_label.anchor_right = 0.5
	speed_label.anchor_top = 1.0
	speed_label.anchor_bottom = 1.0
	speed_label.offset_left = -220.0
	speed_label.offset_right = 220.0
	speed_label.offset_top = -66.0
	speed_label.offset_bottom = -34.0
	speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	speed_label.add_theme_font_override("font", KOREAN_FONT)
	speed_label.add_theme_font_size_override("font_size", 18)
	speed_label.add_theme_color_override("font_color", Color(0.86, 0.94, 1.0))
	speed_label.add_theme_color_override("font_outline_color", Color(0.04, 0.05, 0.08, 0.92))
	speed_label.add_theme_constant_override("outline_size", 4)
	speed_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(speed_label)

	stamina_bar = ProgressBar.new()
	stamina_bar.anchor_left = 0.5
	stamina_bar.anchor_right = 0.5
	stamina_bar.anchor_top = 1.0
	stamina_bar.anchor_bottom = 1.0
	stamina_bar.offset_left = -130.0
	stamina_bar.offset_right = 130.0
	stamina_bar.offset_top = -30.0
	stamina_bar.offset_bottom = -16.0
	stamina_bar.min_value = 0
	stamina_bar.max_value = 100
	stamina_bar.show_percentage = false
	stamina_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(stamina_bar)

	# --- Sprint 15/24: 옥(보석)을 상시 표시 (엽전 패널은 주머니 UI로 대체) ---
	var jade_icon := TextureRect.new()
	jade_icon.texture = _create_jade_icon_texture()
	jade_icon.position = Vector2(14, 8)
	jade_icon.size = Vector2(26, 26)
	jade_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	jade_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	jade_panel.add_child(jade_icon)

	jade_label = Label.new()
	jade_label.position = Vector2(46, 4)
	jade_label.size = Vector2(150, 32)
	jade_label.add_theme_font_override("font", KOREAN_FONT)
	jade_label.add_theme_font_size_override("font_size", 22)
	jade_label.add_theme_color_override("font_color", Color(0.56, 0.96, 0.78))
	jade_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	jade_panel.add_child(jade_label)

	# --- Sprint 15: 석재 기술 패널 (옥 패널 아래) ---
	var res_bg := Panel.new()
	res_panel = res_bg
	res_bg.anchor_left = 1.0
	res_bg.anchor_right = 1.0
	res_bg.offset_left = -210
	res_bg.offset_right = -16
	res_bg.offset_top = 92
	res_bg.offset_bottom = 126
	var rsb := StyleBoxFlat.new()
	rsb.bg_color = Color(0.08, 0.10, 0.07, 0.85)
	rsb.border_width_left = 2
	rsb.border_width_right = 2
	rsb.border_width_top = 2
	rsb.border_width_bottom = 2
	rsb.border_color = Color(0.72, 0.58, 0.36)
	rsb.corner_radius_top_left = 10
	rsb.corner_radius_top_right = 10
	rsb.corner_radius_bottom_left = 10
	rsb.corner_radius_bottom_right = 10
	res_bg.add_theme_stylebox_override("panel", rsb)
	res_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(res_bg)

	resource_label = Label.new()
	resource_label.position = Vector2(12, 2)
	resource_label.size = Vector2(186, 26)
	resource_label.add_theme_font_override("font", KOREAN_FONT)
	resource_label.add_theme_font_size_override("font_size", 14)
	resource_label.add_theme_color_override("font_color", Color(0.94, 0.84, 0.62))
	resource_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	res_bg.add_child(resource_label)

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
	btn_mute.offset_top = 134.0
	btn_mute.offset_bottom = 170.0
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
	btn_volume.offset_top = 174.0
	btn_volume.offset_bottom = 210.0
	_style_hud_small_button(btn_volume)
	btn_volume.pressed.connect(func() -> void:
		unlock_audio()
		cycle_volume()
	)
	hud_layer.add_child(btn_volume)

	# --- Sprint 13: 월드맵 버튼 (top-right, under volume) ---
	btn_worldmap = Button.new()
	btn_worldmap.anchor_left = 1.0
	btn_worldmap.anchor_right = 1.0
	btn_worldmap.offset_left = -210.0
	btn_worldmap.offset_right = -16.0
	btn_worldmap.offset_top = 214.0
	btn_worldmap.offset_bottom = 250.0
	btn_worldmap.text = "월드맵 (M)"
	_style_hud_small_button(btn_worldmap)
	btn_worldmap.add_theme_color_override("font_color", Color(0.98, 0.90, 0.62))
	btn_worldmap.pressed.connect(func() -> void:
		unlock_audio()
		toggle_world_map()
	)
	hud_layer.add_child(btn_worldmap)

	# --- Sprint 35: 이야기 조각 도감 버튼 (월드맵 옆 · 단축키 K) ---
	btn_codex = Button.new()
	btn_codex.anchor_left = 1.0
	btn_codex.anchor_right = 1.0
	btn_codex.offset_left = -420.0
	btn_codex.offset_right = -216.0
	btn_codex.offset_top = 294.0
	btn_codex.offset_bottom = 330.0
	btn_codex.text = "이야기 도감"
	_style_hud_small_button(btn_codex)
	btn_codex.add_theme_color_override("font_color", Color(0.96, 0.88, 0.66))
	btn_codex.pressed.connect(func() -> void:
		unlock_audio()
		toggle_story_codex()
	)
	hud_layer.add_child(btn_codex)

	# --- Sprint 15: 개발자/유저 모드 전환 버튼 (F1 · ` · ?dev=1) ---
	btn_dev = Button.new()
	btn_dev.anchor_left = 1.0
	btn_dev.anchor_right = 1.0
	btn_dev.offset_left = -210.0
	btn_dev.offset_right = -16.0
	btn_dev.offset_top = 254.0
	btn_dev.offset_bottom = 290.0
	btn_dev.text = "개발자 모드: 켬 (F1)" if debug_mode else "개발자 모드: 끔 (F1)"
	_style_hud_small_button(btn_dev)
	btn_dev.add_theme_color_override("font_color", Color(0.72, 0.88, 0.98))
	btn_dev.pressed.connect(func() -> void:
		toggle_debug_mode()
	)
	hud_layer.add_child(btn_dev)

	# --- Sprint 15: 개발자 모드 전용 정보 패널 (좌표·웨이브·디버그 상태) ---
	debug_label = Label.new()
	debug_label.position = Vector2(16, 292)
	debug_label.size = Vector2(360, 320)
	debug_label.add_theme_font_override("font", KOREAN_FONT)
	debug_label.add_theme_font_size_override("font_size", 13)
	debug_label.add_theme_color_override("font_color", Color(0.68, 0.94, 1.0))
	debug_label.add_theme_color_override("font_outline_color", Color(0.04, 0.05, 0.08, 0.95))
	debug_label.add_theme_constant_override("outline_size", 3)
	debug_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	debug_label.visible = debug_mode
	debug_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(debug_label)

	# --- Sprint 13: 탐험 진행도 (top-left, under HUD backdrop) ---
	explore_label = Label.new()
	explore_label.position = Vector2(16, 134)
	explore_label.size = Vector2(330, 92)
	explore_label.add_theme_font_override("font", KOREAN_FONT)
	explore_label.add_theme_font_size_override("font_size", 13)
	explore_label.add_theme_color_override("font_color", Color(0.86, 0.94, 0.90))
	explore_label.add_theme_color_override("font_outline_color", Color(0.06, 0.06, 0.08, 0.9))
	explore_label.add_theme_constant_override("outline_size", 3)
	hud_layer.add_child(explore_label)

	# --- Sprint 13: 근접 안내 패널 (보부상·조선소·제단·랜드마크·이정표) ---
	nearby_panel = Panel.new()
	nearby_panel.position = Vector2(322, 548)
	nearby_panel.size = Vector2(640, 150)
	var np_sb := StyleBoxFlat.new()
	np_sb.bg_color = Color(0.07, 0.08, 0.11, 0.86)
	np_sb.border_width_left = 2
	np_sb.border_width_right = 2
	np_sb.border_width_top = 2
	np_sb.border_width_bottom = 2
	np_sb.border_color = Color(0.92, 0.78, 0.42)
	np_sb.corner_radius_top_left = 12
	np_sb.corner_radius_top_right = 12
	np_sb.corner_radius_bottom_left = 12
	np_sb.corner_radius_bottom_right = 12
	nearby_panel.add_theme_stylebox_override("panel", np_sb)
	nearby_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nearby_panel.visible = false
	hud_layer.add_child(nearby_panel)
	nearby_label = Label.new()
	nearby_label.position = Vector2(16, 10)
	nearby_label.size = Vector2(608, 130)
	nearby_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nearby_label.add_theme_font_override("font", KOREAN_FONT)
	nearby_label.add_theme_font_size_override("font_size", 15)
	nearby_label.add_theme_color_override("font_color", Color(1.0, 0.95, 0.82))
	nearby_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nearby_panel.add_child(nearby_label)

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

	# --- Audio players (BGM crossfade x2 + SFX pool) ---
	_ensure_bgm_players()
	for _i in range(4):
		var sp := AudioStreamPlayer.new()
		add_child(sp)
		sfx_players.append(sp)
	_update_audio_button_labels()


func _ensure_bgm_players() -> void:
	if not bgm_players.is_empty():
		return
	for _i in range(2):
		var p := AudioStreamPlayer.new()
		add_child(p)
		p.volume_db = -80.0
		bgm_players.append(p)
	bgm_player = bgm_players[0]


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
	sb_dis.bg_color = Color(0.05, 0.06, 0.09, 0.90)
	sb_dis.border_width_left = 2
	sb_dis.border_width_right = 2
	sb_dis.border_width_top = 2
	sb_dis.border_width_bottom = 2
	sb_dis.border_color = Color(0.68, 0.60, 0.42)
	sb_dis.corner_radius_top_left = 9
	sb_dis.corner_radius_top_right = 9
	sb_dis.corner_radius_bottom_left = 9
	sb_dis.corner_radius_bottom_right = 9
	b.add_theme_stylebox_override("disabled", sb_dis)
	b.add_theme_color_override("font_disabled_color", Color(0.90, 0.86, 0.76))
	b.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.04, 0.95))
	b.add_theme_constant_override("outline_size", 2)
	hud_layer.add_child(b)
	return b


func _get_context_action() -> Dictionary:
	if is_game_over or (is_victory and not post_victory_explore):
		return {"id": "", "label": "", "enabled": false}
	if not peddler.is_empty() and get_peddler_active() and absf(king_x - float(peddler.get("x", 910.0))) <= 90.0:
		return {"id": "peddler", "label": "보부상 봇짐 (%d엽전)" % int(peddler.get("cost", 3)), "enabled": can_buy_peddler_bundle()}
	for f in forests:
		if not bool(f.get("gone", false)) and int(f.get("trees_left", 0)) > 0 and absf(king_x - float(f.get("sign_x", f["x"]))) <= 80.0:
			var max_o := int(balance.get_value("builder_work", "max_cut_orders", 2))
			if int(f.get("cut_orders", 0)) < max_o:
				return {"id": "lumber", "label": "벌목 지시 (%d엽전 · 남은 소나무 %d)" % [1, int(f["trees_left"])], "enabled": king_coins >= 1}
			return {"id": "lumber", "label": "벌목 대기 밀림 (%d/%d)" % [int(f.get("cut_orders", 0)), max_o], "enabled": false}
	# Sprint 16: 분산 나무 가까이에서도 엽전 1닢으로 벌목 지시
	var near_tree_i := get_tree_at(king_x, 0.0, true)
	if near_tree_i != -1:
		var nt: Dictionary = trees[near_tree_i]
		if bool(nt.get("alive", true)):
			var max_ot := int(balance.get_value("builder_work", "max_cut_orders", 2))
			if int(nt.get("cut_orders", 0)) < max_ot:
				return {"id": "lumber", "label": "나무 벌목 지시 (%d엽전 → 엽전 %d)" % [int(nt.get("order_cost", 1)), int(nt.get("yield_coins", 1))], "enabled": king_coins >= 1}
			return {"id": "lumber", "label": "벌목 대기 밀림 (%d/%d)" % [int(nt.get("cut_orders", 0)), max_ot], "enabled": false}
	if not dice_board.is_empty() and absf(king_x - float(dice_board.get("x", 680.0))) <= 90.0:
		return {"id": "dice", "label": "주사위 굴리기 (%d엽전)" % int(dice_board.get("cost", 2)), "enabled": can_roll_dice()}
	var near_site := _get_near_mount_site(100.0)
	if not near_site.is_empty() and not _is_mount_unlocked(str(near_site["id"])):
		var sid := str(near_site["id"])
		if bool(near_site.get("appearing", false)):
			return {"id": "mount_site", "label": "%s — 영수 강림 중…" % str(near_site["label"]), "enabled": false}
		var lock_txt := get_mount_site_lock_reason(sid)
		if lock_txt != "":
			return {"id": "mount_site", "label": "%s — %s" % [str(near_site["label"]), lock_txt], "enabled": false}
		var paid := int(near_site.get("paid_jades", 0))
		var total := int(near_site.get("cost", 0))
		return {"id": "mount_site", "label": "%s 봉헌 (%d/%d · 옥 1개)" % [str(near_site["label"]), paid, total], "enabled": _can_offer_jade_at_mount_site(sid)}
	if not hermit.is_empty() and not hermit_unlocked and absf(king_x - float(hermit["x"])) <= 95.0:
		var hcost := int(hermit.get("cost", 3))
		return {"id": "hermit", "label": "은둔자 장수 청하기 (옥 %d)" % hcost, "enabled": get_total_jades() >= hcost}
	for st_i in range(stone_statues.size()):
		var stq: Dictionary = stone_statues[st_i]
		if not bool(stq.get("opened", false)) and absf(king_x - float(stq["x"])) <= 95.0:
			var scost := int(stq.get("cost", 2))
			return {"id": "statue:%d" % st_i, "label": "%s 봉헌 (옥 %d)" % [str(stq["label"]), scost], "enabled": get_total_jades() >= scost}
	if absf(king_x - mount_stable_x) <= 90.0:
		var nm := _next_mount_id()
		if nm != current_mount:
			return {"id": "mount", "label": "탈것 바꾸기 → %s" % _mount_label(nm), "enabled": true}
	if _get_near_signpost() != -1:
		if signpost_cooldown <= 0.0:
			return {"id": "signpost", "label": "이정표: 본진으로 귀환", "enabled": true}
		return {"id": "signpost", "label": "이정표 귀환 (%.0f초 후)" % signpost_cooldown, "enabled": false}
	# Sprint 17: 작은 귀문 미션 목표 — 낮에 무관 분대 출동
	for gi in range(small_gates.size()):
		var sg: Dictionary = small_gates[gi]
		if not bool(sg.get("destroyed", false)) and absf(king_x - float(sg["x"])) <= 120.0:
			var has_off := count_units(Job.OFFICER) > 0
			if phase != Phase.DAY:
				return {"id": "small_gate:%d" % gi, "label": "작은 귀문 — 낮에만 공격 가능", "enabled": false}
			if not has_off:
				return {"id": "small_gate:%d" % gi, "label": "작은 귀문 — 무관 승급 필요 (활잡이 4엽전)", "enabled": false}
			return {"id": "small_gate:%d" % gi, "label": "무관 출동: 작은 귀문 공략 (체력 %d/%d)" % [int(sg["hp"]), int(sg["max_hp"])], "enabled": true}
	# Sprint 17: 넓어진 맵 탐험 이벤트 — 엽전으로 조건을 채워 완료
	for ei in range(exploration_events.size()):
		var ev: Dictionary = exploration_events[ei]
		if bool(ev.get("completed", false)) or str(ev.get("kind", "")) == "ambush":
			continue
		if absf(king_x - float(ev["x"])) <= 90.0:
			var ecost := int(ev.get("cost", 0))
			return {"id": "explore:%d" % ei, "label": "%s (%d엽전)" % [str(ev["label"]), ecost], "enabled": king_coins >= ecost}
	# Sprint 24: 섬 고유 보장 옥 획득처·고유 이벤트
	if not island_jade_site.is_empty() and not bool(island_jade_site.get("opened", false)) and absf(king_x - float(island_jade_site["x"])) <= 95.0:
		var jcost := int(island_jade_site.get("cost", 2))
		return {"id": "island_jade", "label": "%s (%d엽전 · 옥 %d)" % [str(island_jade_site["label"]), jcost, int(island_jade_site.get("jades", 2))], "enabled": king_coins >= jcost}
	for iev_i in range(island_events.size()):
		var iev_d: Dictionary = island_events[iev_i]
		if bool(iev_d.get("completed", false)):
			continue
		if absf(king_x - float(iev_d["x"])) <= 90.0:
			var icost := int(iev_d.get("cost", 1))
			return {"id": "island_event:%d" % iev_i, "label": "%s (%d엽전)" % [str(iev_d["label"]), icost], "enabled": king_coins >= icost}
	if can_recruit_fire_master():
		return {"id": "fire_master", "label": "화포장 영입 (%d엽전)" % int(balance.get_value("fire_master", "cost", 8)), "enabled": true}
	return {"id": "", "label": "", "enabled": false}


func _get_unlocked_mount_ids() -> Array:
	var out: Array = []
	var order: Array = balance.data.get("mounts", {}).get("order", ["horse", "bull", "noru", "tiger", "haetae"])
	for mid in order:
		if _is_mount_unlocked(str(mid)):
			out.append(str(mid))
	if out.is_empty():
		out.append("horse")
	return out


func _mount_label(mount_id: String) -> String:
	return str(balance.data.get("mounts", {}).get(mount_id, {}).get("label", mount_id))


func _next_mount_id() -> String:
	var order := _get_unlocked_mount_ids()
	var idx := order.find(current_mount)
	return str(order[(idx + 1) % order.size()])


func _do_context_action() -> void:
	var act := _get_context_action()
	if not bool(act.get("enabled", false)):
		return
	match str(act.get("id", "")):
		"peddler":
			_spawn_slot_fly(king_x, float(peddler.get("x", 910.0)), int(peddler.get("cost", 3)))
			_spawn_slot_burst(float(peddler.get("x", 910.0)), int(peddler.get("cost", 3)), int(peddler.get("cost", 3)))
			var pres := open_peddler_bundle()
			if bool(pres.get("ok", false)):
				add_banner(last_peddler_result, 2.2)
		"lumber":
			drop_coin()
		"dice":
			roll_dice()
		"mount":
			switch_mount(_next_mount_id())
		"mount_site":
			var ns := _get_near_mount_site(100.0)
			if not ns.is_empty():
				offer_jade_to_mount_site(str(ns["id"]))
		"hermit":
			recruit_hermit()
		"signpost":
			use_signpost_return()
		"fire_master":
			recruit_fire_master()
		_:
			var aid := str(act.get("id", ""))
			if aid.begins_with("statue:"):
				pray_statue(int(aid.substr(7)))
			elif aid.begins_with("small_gate:"):
				var gi2 := int(aid.substr(11))
				if gi2 >= 0 and gi2 < small_gates.size():
					var sg_side := int(small_gates[gi2].get("side", -1))
					if command_squad_attack_small_gate(sg_side):
						add_banner("무관 출동! 작은 귀문 공략 (%s)" % ("왼쪽" if sg_side < 0 else "오른쪽"), 2.2)
			elif aid.begins_with("explore:"):
				drop_coin()
			elif aid == "island_jade":
				drop_coin()
			elif aid.begins_with("island_event:"):
				drop_coin()


func _do_promote_officer() -> void:
	promote_officer()


func _do_squad_attack() -> void:
	var best_kind := ""
	var best_idx := -1
	var best_d := INF
	for i in range(small_gates.size()):
		if not bool(small_gates[i].get("destroyed", false)) and phase == Phase.DAY:
			var dg := absf(float(small_gates[i]["x"]) - king_x)
			if dg < best_d:
				best_d = dg
				best_kind = "small"
				best_idx = i
	for i in range(portals.size()):
		if not portals[i].get("destroyed", false):
			var dd := absf(float(portals[i]["x"]) - king_x)
			if dd < best_d:
				best_d = dd
				best_kind = "portal"
				best_idx = i
	if best_kind == "small":
		var sg_side := int(small_gates[best_idx]["side"])
		if command_squad_attack_small_gate(sg_side):
			add_banner("무관 출동! 작은 귀문 공략 (%s)" % ("왼쪽" if sg_side < 0 else "오른쪽"), 2.0)
	elif best_kind == "portal":
		if command_squad_attack_portal(best_idx):
			add_banner("무관 출동! %s 큰 귀문 공략" % ("왼쪽" if best_idx == 0 else "오른쪽"), 2.0)


func _do_mount_special() -> void:
	var res := use_mount_special()
	if bool(res.get("ok", false)):
		play_sfx("cannon")


func _process(delta: float) -> void:
	if is_headless_test:
		return
	# Sprint 22: 어보 낙하·탈취 순간 짧은 슬로모션 (실시간 _process에만 적용 — 테스트 step_simulation 불변)
	var real_delta := delta
	if seal_slowmo_timer > 0.0:
		seal_slowmo_timer = maxf(0.0, seal_slowmo_timer - real_delta)
		delta = real_delta * seal_slowmo_scale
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
	_step_bgm_crossfade(delta)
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
	for b in [btn_mute, btn_volume, btn_action, btn_promote, btn_squad, btn_special, btn_worldmap, btn_dev, btn_codex]:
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
	pointer_press_origin = screen_pos
	pointer_drag_dist = 0.0
	pointer_down_dy = 0.0
	drop_gesture_active = false
	drop_gesture_timer = 0.0
	drop_gesture_total = 0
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
	drop_gesture_active = false
	pointer_down_dy = 0.0


func handle_world_pointer_move(screen_pos: Vector2) -> bool:
	# Sprint 23: 아래로 끌면 엽전 드롭 제스처 (유지하면 간격마다 연속 드롭)
	if not pointer_held:
		return false
	pointer_screen_pos = screen_pos
	pointer_drag_dist = absf(screen_pos.x - pointer_press_origin.x)
	pointer_dir = -1.0 if screen_pos.x < _get_king_screen_x() else 1.0
	var dg: Dictionary = balance.data.get("drop_gesture", {}) if balance.data.get("drop_gesture", {}) is Dictionary else {}
	var dy := screen_pos.y - pointer_press_origin.y
	pointer_down_dy = dy
	var thr := float(dg.get("drag_down_px", 42.0))
	var rel := float(dg.get("release_up_px", 26.0))
	if dy >= thr:
		if not drop_gesture_active:
			drop_gesture_active = true
			drop_gesture_timer = 0.0
			drop_gesture_total = 0
		pointer_dir = 0.0
	elif drop_gesture_active and dy < rel:
		drop_gesture_active = false
	return drop_gesture_active


func _on_drop_key_pressed() -> void:
	# Sprint 23: 키보드 드롭 — 누르면 1닢, 길게 누르면 연속 드롭
	drop_gesture_total = 0
	if drop_coin():
		drop_gesture_total += 1
		drop_gesture_linger = float(balance.get_value("drop_gesture", "hud_linger_sec", 1.6))
	key_drop_held = true
	key_drop_timer = float(balance.get_value("drop_gesture", "key_hold_delay_sec", 0.35))


func _on_drop_key_released() -> void:
	key_drop_held = false
	key_drop_timer = 0.0


func _get_king_screen_x() -> float:
	if cam == null or get_viewport() == null:
		return 640.0
	return get_viewport_rect().size.x * 0.5 + (king_x - cam.position.x)


func _unhandled_input(event: InputEvent) -> void:
	if intro_active:
		# Sprint 31 (38번): 인트로 중에는 이동·드롭 입력을 막는다 — Esc = 전체 건너뛰기(즉시 본진), Enter/Space = 다음 장면 넘어가기(마지막 장면은 시작)
		if event is InputEventKey and event.pressed and not event.echo:
			if event.keycode == KEY_ESCAPE:
				skip_intro()
			elif event.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
				advance_intro()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_F1, KEY_QUOTELEFT, KEY_F9]:
			toggle_debug_mode()
			return
		if game_started and debug_mode and _handle_debug_key(event.keycode):
			return
		if game_started and event.keycode == KEY_K:
			toggle_story_codex()
			return
		if event.keycode == KEY_ESCAPE and story_codex_open:
			close_story_codex()
			return
		if story_codex_open:
			return
		if game_started and event.keycode == KEY_M:
			toggle_world_map()
			return
		if event.keycode == KEY_ESCAPE and world_map_open:
			close_world_map()
			return
	if is_game_over or (is_victory and not post_victory_explore) or not game_started:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_SPACE, KEY_DOWN, KEY_S]:
			_on_drop_key_pressed()
	elif event is InputEventKey and not event.pressed:
		if event.keycode in [KEY_SPACE, KEY_DOWN, KEY_S]:
			_on_drop_key_released()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			handle_world_pointer_press(event.position, _get_king_screen_x())
		else:
			handle_world_pointer_release()
	elif event is InputEventMouseMotion and pointer_held:
		handle_world_pointer_move(event.position)
	elif event is InputEventScreenTouch:
		if event.pressed:
			handle_world_pointer_press(event.position, _get_king_screen_x())
		else:
			handle_world_pointer_release()
	elif event is InputEventScreenDrag and pointer_held:
		handle_world_pointer_move(event.position)


func _get_move_axis() -> float:
	if drop_gesture_active:
		return 0.0
	if story_codex_open:
		return 0.0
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


func _speed_tier_mult(tier: int) -> float:
	var st: Dictionary = {}
	var mv: Variant = balance.data.get("movement", {})
	if mv is Dictionary and (mv as Dictionary).get("speed_tiers", {}) is Dictionary:
		st = (mv as Dictionary).get("speed_tiers", {})
	match tier:
		2: return float(st.get("sprint_mult", 1.5))
		1: return float(st.get("run_mult", 1.0))
	return float(st.get("walk_mult", 0.5))


func _desired_speed_tier() -> int:
	# Sprint 18: 아날로그 드래그(드래그 거리) / 키보드(짧게=걷기, 계속=달리기, Shift=전력질주)
	if speed_tier_override >= 0:
		return speed_tier_override
	if absf(move_input_override) > 0.01:
		return 1
	var st: Dictionary = {}
	var mv: Variant = balance.data.get("movement", {})
	if mv is Dictionary and (mv as Dictionary).get("speed_tiers", {}) is Dictionary:
		st = (mv as Dictionary).get("speed_tiers", {})
	if pointer_held:
		var d := absf(pointer_screen_pos.x - pointer_press_origin.x)
		if d >= float(st.get("drag_run_max_px", 190.0)):
			return 2
		if d >= float(st.get("drag_walk_max_px", 70.0)):
			return 1
		return 0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_LEFT) or Input.is_key_pressed(KEY_RIGHT):
		if Input.is_key_pressed(KEY_SHIFT):
			return 2
		if move_hold_time >= float(st.get("keyboard_walk_hold_sec", 0.35)):
			return 1
		return 0
	return 0


func step_simulation(delta: float) -> void:
	if is_game_over or not game_started:
		return
	if is_victory and not post_victory_explore:
		return
	if intro_active:
		_step_intro(delta)
		return
	_update_pouch_ui(delta)

	if king_invuln > 0.0:
		king_invuln = maxf(0.0, king_invuln - delta)
	if retaliation_timer > 0.0:
		retaliation_timer = maxf(0.0, retaliation_timer - delta)
	if retreat_warning_timer > 0.0:
		retreat_warning_timer = maxf(0.0, retreat_warning_timer - delta)
	if sapsal_bark_timer > 0.0:
		sapsal_bark_timer = maxf(0.0, sapsal_bark_timer - delta)
	if signpost_cooldown > 0.0:
		signpost_cooldown = maxf(0.0, signpost_cooldown - delta)
	if sailing_anim_timer > 0.0:
		sailing_anim_timer = maxf(0.0, sailing_anim_timer - delta)
	if banner_override_timer > 0.0:
		banner_override_timer = maxf(0.0, banner_override_timer - delta)
		if banner_override_timer <= 0.0:
			banner_override_text = ""
	if island_entry_timer > 0.0:
		island_entry_timer = maxf(0.0, island_entry_timer - delta)
		if island_entry_timer <= 0.0:
			hide_island_entry_notice()
	if general_encounter_fx > 0.0:
		general_encounter_fx = maxf(0.0, general_encounter_fx - delta)
		if general_encounter_fx <= 0.0:
			general_encounter_kind = ""
	if seal_alert_timer > 0.0:
		seal_alert_timer = maxf(0.0, seal_alert_timer - delta)
	if job_loss_flash_timer > 0.0:
		job_loss_flash_timer = maxf(0.0, job_loss_flash_timer - delta)
	if tap_nudge_timer > 0.0:
		tap_nudge_timer = maxf(0.0, tap_nudge_timer - delta)
	if ripple_timer > 0.0:
		ripple_timer = maxf(0.0, ripple_timer - delta)
	if mount_special_cd > 0.0:
		mount_special_cd = maxf(0.0, mount_special_cd - delta)
	if seal_track_timer > 0.0:
		seal_track_timer = maxf(0.0, seal_track_timer - delta)
	if drop_gesture_linger > 0.0:
		drop_gesture_linger = maxf(0.0, drop_gesture_linger - delta)
	if drop_btn_held:
		drop_hold_timer -= delta
		if drop_hold_timer <= 0.0:
			drop_hold_timer = 0.28
			if drop_coin():
				drop_gesture_total += 1
				drop_gesture_linger = float(balance.get_value("drop_gesture", "hud_linger_sec", 1.6))
	# Sprint 23: 엽전 드롭 제스처 — 아래로 끌어 유지하면 일정 간격으로 계속 떨어뜨린다
	if drop_gesture_active and pointer_held:
		drop_gesture_timer -= delta
		if drop_gesture_timer <= 0.0:
			if drop_coin():
				drop_gesture_total += 1
			drop_gesture_timer = float(balance.get_value("drop_gesture", "interval_sec", 0.28))
	# Sprint 23: 키보드 드롭 — 누르면 1닢, 길게 누르면 일정 간격으로 연속 드롭
	if key_drop_held:
		key_drop_timer -= delta
		if key_drop_timer <= 0.0:
			if drop_coin():
				drop_gesture_total += 1
				drop_gesture_linger = float(balance.get_value("drop_gesture", "hud_linger_sec", 1.6))
			key_drop_timer = float(balance.get_value("drop_gesture", "key_hold_interval_sec", 0.28))

	for i in range(drop_fx_list.size() - 1, -1, -1):
		drop_fx_list[i]["age"] = float(drop_fx_list[i]["age"]) + delta
		if float(drop_fx_list[i]["age"]) > 0.65:
			drop_fx_list.remove_at(i)

	# 1. King movement (Sprint 18: 아날로그 드래그 · 키보드 3단계 속도(걷기/달리기/전력질주) + 탈것 지구력)
	var axis := _get_move_axis()
	king_moving = absf(axis) > 0.01
	var tier_mult := 1.0
	if king_moving:
		king_facing = signf(axis)
		move_hold_time += delta
		var want_tier := _desired_speed_tier()
		if stamina_tired and want_tier >= 1:
			want_tier = 0
		speed_tier = want_tier
		tier_mult = _speed_tier_mult(speed_tier)
		var urange := get_unlocked_x_range()
		var lo := maxf(world_min_x + 40.0, urange.x + 40.0)
		var hi := minf(world_max_x - 40.0, urange.y - 40.0)
		var nx := king_x + axis * king_speed * tier_mult * delta * get_king_tree_slow_mult(king_x)
		var nclamped := nx
		if king_x >= lo and king_x <= hi:
			nclamped = clampf(nx, lo, hi)
		else:
			# 텔레포트된 경우(테스트·디버그)에는 잠긴 구역 밖에서도 자유 이동
			nclamped = clampf(nx, world_min_x + 40.0, world_max_x - 40.0)
		if absf(nclamped - nx) > 0.01 and king_moving:
			# 잠긴 구역 앞에서 막힘 — 안내 (스팸 방지)
			if banner_override_timer <= 0.0:
				add_banner("아직 이 너머로는 갈 수 없습니다 — 본진을 키워 구역을 여세요", 2.2)
		king_x = nclamped
		ride_cycle += delta * king_speed * tier_mult * 0.055
	else:
		move_hold_time = 0.0
		speed_tier = 0
		ride_cycle += delta * 2.0
	# Sprint 18: 탈것 지구력 — 전력질주는 기력을 소모하고, 0이 되면 지쳐 걷기까지만 가능
	var mcfg0: Dictionary = balance.data.get("mounts", {}) if balance.data.get("mounts", {}) is Dictionary else {}
	var mount_cfg0: Dictionary = mcfg0.get(current_mount, {}) if mcfg0.get(current_mount, {}) is Dictionary else {}
	var sprint_drain := float(mount_cfg0.get("sprint_drain_per_sec", balance.get_value("stamina", "sprint_drain_per_sec", 12.0)))
	if king_moving and speed_tier == 2:
		mount_stamina = maxf(0.0, mount_stamina - sprint_drain * delta)
		if mount_stamina <= 0.0 and not stamina_tired:
			stamina_tired = true
			add_banner("탈것이 지쳐 헥헥거립니다! 천천히 달리거나 멈추면 회복됩니다", 2.6)
			play_sfx("hit")
	else:
		var regen := float(balance.get_value("stamina", "regen_idle_per_sec", 6.0))
		if king_moving:
			regen = float(balance.get_value("stamina", "regen_walk_per_sec", 3.0)) if speed_tier == 0 else float(balance.get_value("stamina", "regen_run_per_sec", 1.5))
		if _get_near_stamina_spot() != -1:
			regen = maxf(regen, float(balance.get_value("stamina", "spot_regen_per_sec", 30.0)))
		mount_stamina = minf(mount_max_stamina, mount_stamina + regen * delta)
		if stamina_tired and mount_stamina >= mount_max_stamina * float(balance.get_value("stamina", "tired_recover_threshold", 0.3)):
			stamina_tired = false
			add_banner("탈것의 기력이 돌아왔습니다 — 다시 전력질주할 수 있습니다", 2.0)
	_check_mount_discoveries()
	_check_hidden_piece_discoveries()
	_update_jangseung_warning(delta)
	_update_mount_appearances(delta)
	_update_mount_habitat_cues(delta)

	if royal_seal_dropped:
		royal_seal_age += delta
	if royal_seal_dropped and royal_seal_age >= 0.5 and absf(king_x - royal_seal_x) < 34.0:
		royal_seal_dropped = false
		royal_seal_age = 0.0
		has_royal_seal = true
		add_banner("떨어진 어보를 되찾았습니다!", 2.5)
		play_sfx("win")
		_autosave("royal_seal_recovered")

	# 2. State machine
	phase_timer -= delta
	if phase == Phase.DAY and not dusk_triggered_today and phase_timer <= dusk_warning_sec:
		dusk_triggered_today = true
		phase = Phase.DUSK_WARNING
		dusk_homing_today = true
		add_banner("해질녘! 밤이 오기 전에 이정표(x -1550 / +1550)에서 본진으로 귀환하세요", 3.5)
		phase_changed.emit(phase, day)
	elif phase_timer <= 0.0:
		if phase == Phase.DAY or phase == Phase.DUSK_WARNING:
			_enter_night()
		elif phase == Phase.NIGHT:
			_enter_dawn_summary()
		elif phase == Phase.DAWN_SUMMARY:
			_enter_day()

	# 2a. Sprint 34A: 시간 신호음(닭 울음·부엉이) + 섬 이동 로딩 진행률 + 밤 지연 자산 요청
	_update_time_signals(delta)
	_update_island_load(delta)
	if phase != Phase.DAY:
		_bg_v2_ensure_phase_assets()

	# 2b. Sprint 32 (41번): 첫 귀문 조우 — 처음 귀문을 보았을 때 약한 도깨비가 한 번은 나온다
	if phase == Phase.DAY:
		_update_first_gate_encounters()
	# 3. Night wave spawning (Sprint 14: 당일 편성표 + 3일차부터 양쪽 동시 압박 + 간격 조정)
	if phase == Phase.NIGHT:
		# Sprint 23: 거대 도깨비 예약 등장 (밤 55% 목표 · 도착 후 교전 시간 확보)
		_advance_brute_spawns(night_duration - phase_timer)
		if wave_spawn_queue > 0 and wave_spawn_index < tonight_wave_plan.size():
			wave_spawn_timer -= delta
			if wave_spawn_timer <= 0.0:
				var batch := 1
				var dual_cfg: Dictionary = balance.get_value("wave_scaling", "dual_pressure", {})
				if day >= int(dual_cfg.get("from_day", 3)):
					batch = 2
				for _bi in range(batch):
					if wave_spawn_index >= tonight_wave_plan.size() or wave_spawn_queue <= 0:
						break
					var entry: Dictionary = tonight_wave_plan[wave_spawn_index]
					wave_spawn_index += 1
					wave_spawn_queue -= 1
					if str(entry.get("variant", "")) == "brute":
						continue
					_spawn_dokkaebi(int(entry.get("side", 1)), str(entry.get("variant", "")))
					night_dokkaebi_spawned += 1
				wave_spawn_timer = get_wave_spawn_interval()
		elif wave_spawn_queue > 0 and tonight_wave_plan.is_empty():
			# 편성표가 비어 있는 비정상 상태 복구 (구 세이브 로드 등)
			tonight_wave_plan = _build_tonight_wave_plan(day)
			wave_spawn_index = 0
		elif night_dokkaebi_spawned > 0 and _count_wave_dokkaebis() <= 0 and brute_spawn_index >= brute_spawn_queue.size():
			_flush_night_reward_pool("no_enemies")
			_enter_dawn_summary()

	# 3b. Sprint 14 seq 80: 밤에 성벽 밖으로 나가면 노출 위험 — 주기적으로 추격 도깨비가 붙는다
	if phase == Phase.NIGHT:
		if is_king_exposed_at_night():
			exposure_timer -= delta
			if not exposure_warned:
				exposure_warned = true
				add_banner(str(balance.get_value("night_exposure", "banner", "⚠ 성벽 밖 노출! 어둠 속 도깨비가 세자를 노립니다")), 3.0)
			if exposure_timer <= 0.0:
				var ne_cfg: Dictionary = balance.data.get("night_exposure", {})
				exposure_timer = float(ne_cfg.get("spawn_interval_sec", 6.0))
				var eside := -1 if king_x < 0.0 else 1
				_spawn_dokkaebi(eside, str(ne_cfg.get("variant", "swift")))
				if not dokkaebis.is_empty():
					dokkaebis[dokkaebis.size() - 1]["x"] = clampf(king_x + float(eside) * 110.0, world_min_x + 40.0, world_max_x - 40.0)
					night_dokkaebi_spawned += 1
					exposure_spawns += 1
		else:
			exposure_warned = false

	# 4. Dropped yeopjeon & dropped jade (Sprint 15)
	_update_dropped_coins(delta)
	_update_dropped_jades(delta)

	# 5. Wildlife wander & respawn during daytime
	_update_wildlife(delta)
	# 5b. Sprint 17: 넓어진 맵 매복 이벤트 근접 판정
	_update_exploration_ambushes()

	# 6. Units AI
	_update_units(delta)

	# 6b. Watchtowers auto-arrows & fire cart bombardment & outposts
	_update_towers(delta)
	_update_fire_carts(delta)
	_update_outposts(delta)

	# 6c. Battle fx & particles
	_update_fx(delta)
	_update_tutorial()
	_update_play_notify(delta)

	# 7. General AI (궁장) & Fire Master AI (화포장)
	_update_general(delta)
	_update_general_join(delta)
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
	if explore_buff_timer > 0.0:
		explore_buff_timer = maxf(0.0, explore_buff_timer - delta)
		if explore_buff_timer <= 0.0:
			explore_buff_kind = ""
	if pouch_full_notice_cd > 0.0:
		pouch_full_notice_cd = maxf(0.0, pouch_full_notice_cd - delta)

	# 8c. Sprint 18: 보부상 상시 NPC · 비용 슬롯 연출 · 벌목 터 · 날씨
	_update_merchant(delta)
	_update_slot_fx(delta)
	_update_cleared_lots(delta)
	update_weather_water(delta)

	# 9. Sprint 21: 부랑자 리젠 — 낮/해질녘 동안 꾸준히 보충 (캠프 상한·캠프별 상한·전체 상한)
	_update_vagrant_respawn(delta)

	# 9b. Sprint 22: 마을 붕괴 판정 — 직업 백성 0명 + 회복 불가 상태가 유예 시간 동안 유지될 때만 게임오버
	_update_village_collapse(delta)


func get_dokkaebi_speed() -> float:
	# Sprint 20: 도깨비 속도는 탈것과 무관한 절대 속도(px/s) — 탈것 업그레이드가 추격전에서 실제 이득이 된다
	return float(balance.get_value("dokkaebi", "speed", 190.0))


func get_wave_count_for_day(d: int) -> int:
	# Sprint 14: 웨이브 스케일링 표 (base_by_day) — 초반 1~2일 학습 가능, 3일차부터 상승
	var table: Array = balance.get_value("wave_scaling", "base_by_day", [])
	if table is Array and table.size() > 0:
		var cap0 := int(balance.get_value("wave_scaling", "base_cap", 20))
		var idx := clampi(d - 1, 0, table.size() - 1)
		return mini(cap0, int(table[idx]))
	var base_cnt := int(balance.get_value("dokkaebi", "base_wave_count", 2))
	var growth := int(balance.get_value("dokkaebi", "wave_growth_per_day", 2))
	var cap := int(balance.get_value("dokkaebi", "wave_cap", 20))
	return mini(cap, base_cnt + (d - 1) * growth)


func get_portals_destroyed_count() -> int:
	var c := 0
	for p in portals:
		if p.get("destroyed", false):
			c += 1
	return c


func get_expansion_bonus() -> float:
	# 영토 확장(성벽·망루·논·화차·전초·본진)이 위협을 키우는 구조
	var cfg: Dictionary = balance.get_value("wave_scaling", "expansion", {})
	var bonus := 0.0
	for w in walls:
		bonus += float(int(w["tier"])) * float(cfg.get("wall_tier", 0.02))
	for t in towers:
		bonus += float(int(t["tier"])) * float(cfg.get("tower_tier", 0.02))
	for fp in farm_plots:
		if fp.get("built", false):
			bonus += float(cfg.get("farm_plot", 0.03))
	for fc in fire_carts:
		bonus += float(int(fc["tier"])) * float(cfg.get("fire_cart_tier", 0.03))
	for op in outposts:
		if op.get("built", false) or op.get("site_ready", false):
			bonus += float(cfg.get("outpost", 0.06))
	bonus += float(maxi(0, get_town_tier() - 1)) * float(cfg.get("town_tier", 0.05))
	return minf(float(cfg.get("max_bonus", 0.60)), bonus)


func get_wave_scale_multiplier(for_day: int = -1) -> float:
	var _d := day if for_day < 0 else for_day
	var m := 1.0
	m += float(get_portals_destroyed_count()) * float(balance.get_value("wave_scaling", "portal_destroyed_bonus", 0.20))
	m += get_expansion_bonus()
	return m


func get_wave_threat_text() -> String:
	return "위협 x%.2f (귀문 파괴 +%.0f%% · 영토 +%.0f%%)" % [get_wave_scale_multiplier(), float(get_portals_destroyed_count()) * float(balance.get_value("wave_scaling", "portal_destroyed_bonus", 0.20)) * 100.0, get_expansion_bonus() * 100.0]


func get_wave_spawn_interval(for_day: int = -1) -> float:
	var d := day if for_day < 0 else for_day
	var cfg: Dictionary = balance.get_value("wave_scaling", "spawn_interval", {})
	var base := float(cfg.get("base", 1.6))
	var from_d := int(cfg.get("from_day", 3))
	if d >= from_d:
		base -= float(d - from_d + 1) * float(cfg.get("reduce_per_day", 0.07))
	return maxf(float(cfg.get("min", 0.85)), base)


func is_blood_moon_eve(for_day: int = -1) -> bool:
	var d := day if for_day < 0 else for_day
	return is_blood_moon_night(d + 1)


func get_wave_count_for_night_base(d: int) -> int:
	var base := get_wave_count_for_day(d)
	var reg: Dictionary = _get_region()
	var cnt := int(ceil(float(base) * float(reg.get("wave_mult", 1.0)) * get_wave_scale_multiplier(d)))
	if is_blood_moon_night(d):
		cnt = int(ceil(float(cnt) * float(balance.get_value("blood_moon", "wave_mult", 1.5))))
	elif is_rest_day(d):
		cnt = maxi(1, cnt - int(balance.get_value("blood_moon", "rest_day_wave_reduction", 2)))
	return cnt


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
	if not can_upgrade_town() or bool(town_center.get("constructing", false)):
		return false
	var next_t := get_town_tier() + 1
	var cost := get_town_upgrade_cost(next_t)
	if king_coins < cost:
		return false
	king_coins -= cost
	_spawn_slot_fly(king_x, float(town_center.get("x", 0.0)), cost)
	_begin_construction(town_center, "town_tier_%d" % next_t, next_t)
	add_banner("본진 공사 시작 — 목수가 짓습니다 (%.1f초)" % float(town_center["build_sec"]), 3.0)
	return true


func _town_unlock_text(t: int) -> String:
	if t == 2:
		return "석벽 Lv.3 · 석탑 망루 · 화차 해금 · 내곽/외곽 구역 해금"
	if t == 3:
		return "신기전 해금 · 먼 유적·귀문 구역 해금"
	return ""
	if t == 3:
		return "신기전 해금"
	return ""


func can_upgrade_wall_to(target_tier: int) -> bool:
	# Sprint 15: Lv.2/Lv.3 석벽은 채석장 석재 기술이 필요, Lv.3은 본진 2단계도 필요
	if target_tier == 3:
		return has_quarry_tech and get_town_tier() >= int(balance.get_value("town_center", "unlock_town_tier_for_wall_tier_3", 2))
	if target_tier == 2:
		return has_quarry_tech
	return target_tier == 1


func can_upgrade_tower_to(target_tier: int) -> bool:
	# Sprint 15: 석탑 망루 Lv.2는 본진 2단계 + 채석장 석재 기술
	if target_tier == 2:
		return has_quarry_tech and get_town_tier() >= int(balance.get_value("town_center", "unlock_town_tier_for_tower_tier_2", 2))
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
	if general_present:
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


func _make_event_panel_style(border_col: Color, pad_x: float, pad_y: float) -> StyleBoxFlat:
	# Sprint 36A: 이벤트 메시지용 반투명 어두운 패널(둥근 모서리·금/은테·안쪽 여백)
	var sb := StyleBoxFlat.new()
	sb.bg_color = EVENT_PANEL_BG
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_top = 2
	sb.border_width_bottom = 2
	sb.border_color = border_col
	sb.corner_radius_top_left = 10
	sb.corner_radius_top_right = 10
	sb.corner_radius_bottom_left = 10
	sb.corner_radius_bottom_right = 10
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


func _layout_event_message(label: Label, panel: Panel, text: String, font_size: int, pad_x: float, pad_y: float, max_w: float, top_y: float, line_spacing: int) -> float:
	# Sprint 36A: 이벤트 메시지 하나를 반투명 패널 중앙에 배치. 긴 문장은 자동 줄바꿈하고 패널이 함께 커진다.
	#  반환값 = 패널 하단 y (다음 메시지를 그 아래로 쌓기 위함)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_constant_override("line_spacing", line_spacing)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var inner_max: float = maxf(80.0, max_w - pad_x * 2.0)
	var ms: Vector2 = KOREAN_FONT.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, inner_max, font_size)
	var lh: float = float(KOREAN_FONT.get_height(font_size))
	var lines: int = maxi(1, int(round(ms.y / maxf(1.0, lh))))
	var wrapped: bool = lines > 1 or ms.x > inner_max - 0.5
	var inner_w: float = inner_max if wrapped else clampf(ceilf(ms.x) + 2.0, 40.0, inner_max)
	var text_h: float = ms.y + float(maxi(0, lines - 1)) * float(line_spacing)
	var box_w: float = minf(max_w, inner_w + pad_x * 2.0)
	var box_h: float = text_h + pad_y * 2.0
	var box_x: float = EVENT_PANEL_CENTER_X - box_w * 0.5
	panel.position = Vector2(box_x, top_y)
	panel.size = Vector2(box_w, box_h)
	label.position = Vector2(box_x + pad_x, top_y + pad_y)
	label.size = Vector2(box_w - pad_x * 2.0, text_h)
	label.visible = true
	panel.visible = true
	return top_y + box_h


func _update_event_message_layout() -> void:
	# Sprint 36A: 배너 → 알림 순서로 상단 중앙에 쌓는다. 인트로·섬 진입 안내 중에는 숨김. (v4: 패널 #14101F 72% + 양끝 등불)
	var allow: bool = (not intro_active) and island_entry_timer <= 0.0
	var stack_y := EVENT_STACK_TOP
	var boxes: Array = []
	if banner_label != null and banner_panel != null:
		var btxt: String = banner_label.text if allow else ""
		if btxt == "":
			banner_panel.visible = false
		else:
			stack_y = _layout_event_message(banner_label, banner_panel, btxt, EVENT_BANNER_FONT, EVENT_BANNER_PAD_X, EVENT_BANNER_PAD_Y, EVENT_PANEL_MAX_W, stack_y, EVENT_BANNER_LINE_SPACING) + 4.0
			boxes.append(Rect2(banner_panel.position, banner_panel.size))
	if notify_label != null and notify_panel != null:
		var ntxt: String = ""
		if allow and notify_label.visible:
			ntxt = notify_label.text
		if ntxt == "":
			notify_panel.visible = false
		else:
			stack_y = _layout_event_message(notify_label, notify_panel, ntxt, EVENT_NOTIFY_FONT, EVENT_NOTIFY_PAD_X, EVENT_NOTIFY_PAD_Y, EVENT_PANEL_MAX_W - 40.0, stack_y, EVENT_NOTIFY_LINE_SPACING) + 4.0
			boxes.append(Rect2(notify_panel.position, notify_panel.size))
	_event_stack_bottom = stack_y
	# Sprint 36A-fix: 2줄 배너+2줄 알림이 동시에 떠도 스택 하단이 '이야기 도감' 버튼(y294)을 넘지 않도록 전체 스택을 위로 올린다
	var safe_bottom := 286.0
	if not boxes.is_empty() and stack_y > safe_bottom:
		var shift := minf(stack_y - safe_bottom, maxf(0.0, EVENT_STACK_TOP - 72.0))
		if shift > 0.0:
			for bi in range(boxes.size()):
				var rb: Rect2 = boxes[bi]
				boxes[bi] = Rect2(rb.position.x, rb.position.y - shift, rb.size.x, rb.size.y)
			if banner_panel != null and banner_panel.visible:
				banner_panel.position.y -= shift
				if banner_label != null:
					banner_label.position.y -= shift
			if notify_panel != null and notify_panel.visible:
				notify_panel.position.y -= shift
				if notify_label != null:
					notify_label.position.y -= shift
			stack_y -= shift
			_event_stack_bottom = stack_y
	if event_decor != null:
		event_decor.visible = not boxes.is_empty()
		if not boxes.is_empty():
			event_decor.set_boxes(boxes)
	if seal_alert_label != null and seal_alert_label.visible:
		seal_alert_label.position.y = maxf(232.0, _event_stack_bottom + 2.0)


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
			add_banner("힌트 완료! 이제 섬을 지켜낼 차례입니다.", 2.5)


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
	var cnt := get_wave_count_for_night_base(d)
	var cap := int(balance.get_value("wave_scaling", "scaled_cap", 32))
	if get_wave_scale_multiplier(d) <= 1.001 and not is_blood_moon_night(d):
		cap = maxi(cap, int(balance.get_value("dokkaebi", "wave_cap", 20)))
	return mini(cnt, cap)


func _half_up(x: float) -> int:
	# Sprint 20: GDScript round() 와 Python round() 의 .5 경계 차이를 없애기 위한 공용 반올림
	return int(floor(x + 0.5))


func get_direction_share_left(for_day: int = -1) -> float:
	# Sprint 20: 일차별 방향 분배 — 왼쪽(−1)으로 오는 비율 (표가 없으면 0.5)
	var d := day if for_day < 0 else for_day
	var shares: Variant = balance.get_value("wave_scaling", "direction_share_left_by_day", [])
	if shares is Array and (shares as Array).size() > 0:
		var arr: Array = shares
		return clampf(float(arr[(maxi(1, d) - 1) % arr.size()]), 0.0, 1.0)
	return 0.5


func get_tonight_wave_counts(for_day: int = -1) -> Dictionary:
	# Sprint 20: 일차별 결정론적 웨이브 구성 — 수량 곡선(base_by_day·확장·붉은 달) 위에
	# 특수 개체 등장 시점(from_day·최소 수·비율·상한)을 표로 고정한다.
	var d := day if for_day < 0 else for_day
	var cnt := get_night_wave_count(d)
	var g: Dictionary = balance.get_value("wave_scaling", "guarantees", {})
	var bm := is_blood_moon_night(d)
	var rest := is_rest_day(d)
	# Sprint 23: 섬별 적 구성 차이 (enemy_profile)
	var prof: Dictionary = {}
	var rp_v: Variant = _get_region().get("enemy_profile", {})
	if rp_v is Dictionary:
		prof = rp_v
	var flyer_mult := float(prof.get("flyer_share_mult", 1.0))
	var swift_mult := float(prof.get("swift_share_mult", 1.0))
	var brute_extra_reg := int(prof.get("brute_extra", 0))
	var flyer_max_bonus := int(prof.get("flyer_max_bonus", 0))
	var flyer := 0
	if d >= int(g.get("flyer_from_day", 3)) and cnt >= int(g.get("flyer_min_wave", 4)):
		flyer = maxi(int(g.get("flyer_min", 1)), _half_up(float(cnt) * float(g.get("flyer_share", 0.12)) * flyer_mult))
		if bm:
			flyer += int(g.get("blood_moon_flyer_extra", 1))
		flyer = mini(flyer, int(g.get("flyer_max", 5)) + flyer_max_bonus)
	var brute := 0
	if d >= int(g.get("brute_from_day", 4)) and cnt >= int(g.get("brute_min_wave", 5)):
		brute = maxi(int(g.get("brute_min", 1)), _half_up(float(cnt) * float(g.get("brute_share", 0.08))))
		brute += brute_extra_reg
		if bm:
			brute += int(g.get("blood_moon_brute_extra", 1))
		brute = mini(brute, int(g.get("brute_max", 3)))
	var thief := 0
	if d >= int(g.get("thief_from_day", 4)) and cnt >= int(g.get("thief_min_wave", 5)) and not rest:
		thief = maxi(int(g.get("thief_min", 1)), _half_up(float(cnt) * float(g.get("thief_share", 0.05))))
		if bm:
			thief += int(g.get("blood_moon_thief_extra", 1))
		var tmax := int(g.get("thief_max_per_night_blood_moon", 3)) if bm else int(g.get("thief_max_per_night", 1))
		thief = mini(thief, tmax)
	var swift := 0
	if d >= int(g.get("swift_from_day", 2)):
		swift = maxi(int(g.get("swift_min", 1)), _half_up(float(cnt) * float(g.get("swift_share", 0.25)) * swift_mult))
	# 합이 cnt 를 넘으면 swift → flyer → brute → thief 순으로 줄인다
	var over := swift + flyer + brute + thief - cnt
	if over > 0:
		var cut := mini(over, swift)
		swift -= cut
		over -= cut
	if over > 0:
		var cut2 := mini(over, flyer)
		flyer -= cut2
		over -= cut2
	if over > 0:
		var cut3 := mini(over, brute)
		brute -= cut3
		over -= cut3
	if over > 0:
		thief = maxi(0, thief - over)
	var normal := maxi(0, cnt - swift - flyer - brute - thief)
	return {"normal": normal, "swift": swift, "flyer": flyer, "brute": brute, "thief": thief, "total": cnt}


func _build_tonight_wave_plan(for_day: int = -1) -> Array[Dictionary]:
	# Sprint 14: 당일 밤 웨이브 편성표를 미리 만들어 삽살개 예고와 양쪽 동시 압박에 쓴다
	# Sprint 20: 변종별 수량은 일차별 결정론 표(get_tonight_wave_counts), 좌우 배분은 direction_share_left_by_day
	var d := day if for_day < 0 else for_day
	var plan: Array[Dictionary] = []
	var cnt := get_night_wave_count(d)
	if cnt <= 0:
		return plan
	var counts := get_tonight_wave_counts(d)
	var left_share := get_direction_share_left(d)
	var left_list: Array = []
	var right_list: Array = []
	for vid in ["normal", "swift", "flyer", "brute", "thief"]:
		var v := int(counts.get(vid, 0))
		if v <= 0:
			continue
		var lv := clampi(_half_up(float(v) * left_share), 0, v)
		for k in range(lv):
			left_list.append(vid)
		for k in range(v - lv):
			right_list.append(vid)
	# 위험 변종을 뒤쪽에 배치해 긴장감을 유지
	left_list.sort_custom(func(a, b): return _plan_sort_key(a) < _plan_sort_key(b))
	right_list.sort_custom(func(a, b): return _plan_sort_key(a) < _plan_sort_key(b))
	var max_len := maxi(left_list.size(), right_list.size())
	for i in range(max_len):
		if i < left_list.size():
			plan.append({"side": -1, "variant": str(left_list[i])})
		if i < right_list.size():
			plan.append({"side": 1, "variant": str(right_list[i])})
	return plan


func _plan_sort_key(vid: String) -> int:
	match vid:
		"thief": return 9
		"brute": return 7
		"flyer": return 5
		"swift": return 3
	return 1


func get_tonight_wave_plan() -> Array[Dictionary]:
	if tonight_wave_plan.is_empty():
		return _build_tonight_wave_plan(day)
	return tonight_wave_plan


func get_sapsal_warning() -> String:
	# Sprint 14: 삽살개가 오늘 밤 위협의 방향·규모·변종을 미리 짖어 알림
	if not has_sapsal:
		return ""
	var plan: Array[Dictionary] = get_tonight_wave_plan()
	if plan.is_empty():
		return "삽살개: 오늘 밤은 조용합니다"
	var l_cnt := 0
	var r_cnt := 0
	var l_danger: Array = []
	var r_danger: Array = []
	for e in plan:
		var side := int(e.get("side", 1))
		var vid := str(e.get("variant", "normal"))
		if side < 0:
			l_cnt += 1
		else:
			r_cnt += 1
		if vid in ["brute", "thief", "flyer"]:
			var lbl := str(get_variant_cfg(vid).get("label", vid))
			if side < 0:
				if not l_danger.has(lbl):
					l_danger.append(lbl)
			else:
				if not r_danger.has(lbl):
					r_danger.append(lbl)
	var l_txt := "왼쪽 %d마리" % l_cnt + ("(%s)" % "·".join(PackedStringArray(l_danger)) if not l_danger.is_empty() else "")
	var r_txt := "오른쪽 %d마리" % r_cnt + ("(%s)" % "·".join(PackedStringArray(r_danger)) if not r_danger.is_empty() else "")
	var danger_side := "균형"
	var l_score := l_cnt + l_danger.size() * 2
	var r_score := r_cnt + r_danger.size() * 2
	if l_score > r_score + 1:
		danger_side = "◀ 왼쪽 위협 큼"
	elif r_score > l_score + 1:
		danger_side = "오른쪽 위협 큼 ▶"
	return "삽살개: %s · %s — %s" % [l_txt, r_txt, danger_side]


# ---------------- Sprint 14: 구역 · 사냥터 · 전초기지 · 축복 ----------------
func get_sector_at(x: float) -> Dictionary:
	var secs: Array = balance.get_value("sectors", "list", [])
	for s in secs:
		if x >= float(s.get("x_min", -99999.0)) and x < float(s.get("x_max", 99999.0)):
			return s
	return {}


func get_sector_name_at(x: float) -> String:
	var s := get_sector_at(x)
	if s.is_empty():
		# Sprint 29: 2·3섬(poi_scale 확장)에서 기본 구역표(±81,250) 밖은 양 끝 구역 이름으로 표시
		var secs: Array = balance.get_value("sectors", "list", [])
		if not secs.is_empty() and x > 0.0:
			return str((secs[secs.size() - 1] as Dictionary).get("name", ""))
		if not secs.is_empty():
			return str((secs[0] as Dictionary).get("name", ""))
		return ""
	if bool(balance.get_value("sectors", "free_exploration", false)):
		return str(s.get("name", ""))
	if get_town_tier() < int(s.get("unlock_town_tier", 1)):
		return "%s (본진 %d단계 해금)" % [str(s.get("name", "")), int(s.get("unlock_town_tier", 1))]
	return str(s.get("name", ""))


func is_sector_unlocked_at(x: float) -> bool:
	# Sprint 17: 초반부터 막지 않고 전 구역 탐험 가능 (자유 탐험 규칙)
	if bool(balance.get_value("sectors", "free_exploration", false)):
		return true
	var s := get_sector_at(x)
	if s.is_empty():
		return true
	return get_town_tier() >= int(s.get("unlock_town_tier", 1))


func get_hunting_ground_index_at(x: float, margin: float = 0.0) -> int:
	for i in range(hunting_grounds.size()):
		var hg: Dictionary = hunting_grounds[i]
		if absf(x - float(hg["x"])) <= float(hg["radius"]) + margin:
			return i
	return -1


func get_hunting_ground_building_count(idx: int) -> int:
	if idx < 0 or idx >= hunting_grounds.size():
		return 0
	var hg: Dictionary = hunting_grounds[idx]
	var hx := float(hg["x"])
	var hr := float(hg["radius"])
	var c := 0
	for fp in farm_plots:
		if fp.get("built", false) and absf(float(fp["x"]) - hx) <= hr:
			c += 1
	for fc in fire_carts:
		if int(fc["tier"]) > 0 and absf(float(fc["x"]) - hx) <= hr:
			c += 1
	for op in outposts:
		if (op.get("built", false) or op.get("site_ready", false)) and absf(float(op["x"]) - hx) <= hr:
			c += 1
	return c


func get_hunting_ground_capacity(idx: int) -> int:
	if idx < 0 or idx >= hunting_grounds.size():
		return 0
	var hg: Dictionary = hunting_grounds[idx]
	var cost := int(hg.get("building_capacity_cost", 1))
	return maxi(0, int(hg.get("max_wildlife", 2)) - get_hunting_ground_building_count(idx) * cost)


func _field_tower_links_hunting_ground(tw: Dictionary, hg: Dictionary) -> bool:
	# Sprint 17 후속: 들판 망루(x=4140)는 POI 230px 간격 때문에 사냥터 밖에 있지만,
	# 망루의 보너스 반경(420px)이 사냥터 범위에 닿으면 그 사냥터의 들판 망루로 연결한다.
	# 연결 판정은 양쪽에 같은 식(사냥터 반경 330 + 망루 보너스 반경 420 = 750px)을 쓴다:
	# 서쪽 tower_W(-2300) ↔ 서쪽 사냥터(-2050±330) 250px (사냥터 안) / 동쪽 tower_E(4140) ↔ 동쪽 사냥터(3450±330) 690px (밖).
	if not bool(tw.get("field", false)):
		return false
	var fb: Dictionary = balance.get_value("towers", "field_bonus", {})
	var reach := float(fb.get("radius", 420.0))
	return absf(float(tw["x"]) - float(hg["x"])) <= float(hg["radius"]) + reach


func get_hunting_ground_tower_tiers(idx: int) -> int:
	if idx < 0 or idx >= hunting_grounds.size():
		return 0
	var hg: Dictionary = hunting_grounds[idx]
	var t := 0
	for tw in towers:
		if int(tw["tier"]) <= 0:
			continue
		var d := absf(float(tw["x"]) - float(hg["x"]))
		if d <= float(hg["radius"]) or _field_tower_links_hunting_ground(tw, hg):
			t += int(tw["tier"])
	return t


func get_hunting_efficiency_mult(idx: int) -> float:
	var fb: Dictionary = balance.get_value("towers", "field_bonus", {})
	return 1.0 + float(get_hunting_ground_tower_tiers(idx)) * float(fb.get("hunt_bonus_per_tier", 0.25))


func get_field_tower_tiers_at(x: float) -> int:
	var fb: Dictionary = balance.get_value("towers", "field_bonus", {})
	var rad := float(fb.get("radius", 420.0))
	var t := 0
	for tw in towers:
		if not bool(tw.get("field", false)) or int(tw["tier"]) <= 0:
			continue
		var applies := absf(float(tw["x"]) - x) <= rad
		if not applies:
			# Sprint 17 후속: 사냥터 밖으로 밀린 들판 망루는 연결된 사냥터 범위 전체에 보너스를 적용.
			# 사냥터 안에 자리한 망루(서쪽)는 종전처럼 망루 반경(420px) 규칙만 써서 서쪽 동작은 그대로다.
			for hg in hunting_grounds:
				var tw_d := absf(float(tw["x"]) - float(hg["x"]))
				if absf(x - float(hg["x"])) <= float(hg["radius"]) and tw_d > float(hg["radius"]) and _field_tower_links_hunting_ground(tw, hg):
					applies = true
					break
		if applies:
			t += int(tw["tier"])
	return t


func get_effective_archer_range(ux: float) -> float:
	var base := float(balance.get_value("units", "archer_attack_range", 220.0))
	var fb: Dictionary = balance.get_value("towers", "field_bonus", {})
	return base + float(get_field_tower_tiers_at(ux)) * float(fb.get("archer_range_bonus_per_tier", 45.0))


func is_archer_hunting_allowed() -> bool:
	# Sprint 17: 밤에는 활잡이가 방어 위치를 우선 — 사냥은 낮/해질녘에만
	return phase == Phase.DAY or phase == Phase.DUSK_WARNING


func get_archer_hunt_search_range(_ux: float) -> float:
	# Sprint 30: 성능 — _ux 와 무관한 프레임 상수라 한 프레임에 한 번만 계산
	if _hunt_range_tick == _unit_frame_tick:
		return _hunt_range_value
	var best := 650.0
	if not hunting_grounds.is_empty():
		for i in range(hunting_grounds.size()):
			if get_hunting_ground_capacity(i) > 0:
				best = maxf(best, float(hunting_grounds[i].get("hunt_search_range", 1400.0)))
	# Sprint 17: 모닥불 근처 사냥감도 탐색 범위에 포함 (성벽에서도 모닥불 쪽 사냥감을 본다)
	var cf_range := float(campfire_wildlife_cfg.get("hunt_search_range", 1250.0))
	if cf_range > 0.0:
		best = maxf(best, cf_range)
	_hunt_range_value = best
	_hunt_range_tick = _unit_frame_tick
	return best


func is_camp_displaced(idx: int) -> bool:
	if idx < 0 or idx >= hunting_grounds.size():
		return false
	var hg: Dictionary = hunting_grounds[idx]
	var cx := float(hg["camp_x"])
	var rad := float(hg.get("camp_block_radius", 120.0))
	for op in outposts:
		if (op.get("built", false) or op.get("site_ready", false)) and absf(float(op["x"]) - cx) <= rad:
			return true
	# Sprint 21: 논밭은 캠프를 밀어내지 않는다 (서쪽 논 1칸만 지어도 서쪽 캠프가 사라지던 문제 수정)
	for fc in fire_carts:
		if int(fc["tier"]) > 0 and absf(float(fc["x"]) - cx) <= rad:
			return true
	# Sprint 14 seq 80: 숲이 벌목으로 사라지면 그 숲을 의지하던 캠프도 떠난다
	for f in forests:
		if str(f.get("near_kind", "")) == "camp" and bool(f.get("gone", false)) and absf(float(f.get("near_x", 0.0)) - cx) <= 320.0:
			return true
	return false


func get_employed_villager_count() -> int:
	# Sprint 22: '직업 백성' = 활잡이·목수·농민·무관 (도구 없는 백성·방랑자는 제외)
	return count_units(Job.ARCHER) + count_units(Job.BUILDER) + count_units(Job.FARMER) + count_units(Job.OFFICER)


func get_job_hud_text() -> String:
	return "활잡이 %d · 목수 %d · 농민 %d · 무관 %d  |  백성 %d · 방랑자 %d" % [
		count_units(Job.ARCHER), count_units(Job.BUILDER), count_units(Job.FARMER), count_units(Job.OFFICER),
		count_units(Job.PEASANT), count_units(Job.VAGRANT),
	]


func get_available_recovery_funds() -> int:
	# 회복에 쓸 수 있는 엽전 = 세자 소지 + 금고 + 바닥 미회수 엽전 + 상점 도구 재고(이미 지불)
	var funds := king_coins + vault_coins
	for c in dropped_coins:
		if not bool(c.get("claimed", false)):
			funds += 1
	for sh in shops:
		funds += int(sh.get("stock", 0))
	return funds


func get_village_collapse_status() -> Dictionary:
	# Sprint 22 '마을 붕괴' 판정 기준:
	#  - 직업 백성(활잡이·목수·농민·무관) > 0 → 회복됨
	#  - 도구 없는 백성(PEASANT) > 0 → 최소 도구값 min_tool_cost(2)로 재고용 가능
	#  - 모집 가능한 방랑자 = 현재 방랑자 수 + (낮·해질녘엔 방랑자 보충 경로가 있으므로 1명; 밤은 보충 없음)
	#    → 방랑자 1명 고용(recruit_cost 1) + 최소 도구값(2) = 3닢 필요
	#  - 회수 가능 엽전 = 세자 소지 + 금고 + 바닥 미회수 엽전 + 상점 도구 재고
	#  - 위 어느 경로도 불가(need<0 또는 funds<need)가 grace_sec(2.5초) 유지되면 '마을 붕괴' 게임오버
	var cfg: Dictionary = balance.data.get("village_collapse", {}) if balance.data.get("village_collapse", {}) is Dictionary else {}
	var employed := get_employed_villager_count()
	var peasants := count_units(Job.PEASANT)
	var vagrants := count_units(Job.VAGRANT)
	var funds := get_available_recovery_funds()
	var min_tool := maxi(1, int(cfg.get("min_tool_cost", 2)) - get_tool_cost_discount())
	var recruit_cost := int(cfg.get("recruit_cost", 1))
	var day_respawn := (phase == Phase.DAY or phase == Phase.DUSK_WARNING)
	# 방랑자 보충 경로(캠프 10초 / 캠프가 모두 막히면 떠돌이 방랑자 20초)는 항상 존재하고, 밤에는 다음 낮에 이어진다.
	# 따라서 '모집 가능한 방랑자' = 현재 방랑자 + 보충 경로 1명 (무한 보충이라 붕괴가 영영 막히지 않도록, 실제 관문은 엽전)
	var potential_vagrants := vagrants + 1
	var need := 0
	var path := "employed"
	if employed > 0:
		need = 0
		path = "employed"
	elif peasants > 0:
		need = min_tool
		path = "rearm_peasant"
	elif potential_vagrants > 0:
		need = recruit_cost + min_tool
		path = "recruit_vagrant"
	else:
		need = -1
		path = "no_workers"
	var can_recover := employed > 0 or (need >= 0 and funds >= need)
	return {"employed": employed, "peasants": peasants, "vagrants": vagrants, "potential_vagrants": potential_vagrants,
		"funds": funds, "need": need, "path": path, "can_recover": can_recover, "day_respawn": day_respawn}


func _update_village_collapse(delta: float) -> void:
	var cfg: Dictionary = balance.data.get("village_collapse", {}) if balance.data.get("village_collapse", {}) is Dictionary else {}
	if not bool(cfg.get("enabled", true)):
		return
	if is_game_over or village_collapse_triggered:
		return
	# 어보가 바닥에 떨어졌거나 도깨비가 들고 도망치는 동안에는 어보 탈취/회수가 우선 — 마을 붕괴 판정을 잠시 멈춘다
	if royal_seal_dropped or not _find_seal_carrier().is_empty():
		village_collapse_timer = 0.0
		return
	var st := get_village_collapse_status()
	if bool(st["can_recover"]):
		village_collapse_timer = 0.0
		return
	village_collapse_timer += delta
	if village_collapse_timer >= float(cfg.get("grace_sec", 2.5)):
		village_collapse_triggered = true
		_trigger_game_over("마을 붕괴 — 직업 백성이 모두 사라지고, 다시 일으킬 방랑자도 엽전도 없습니다.", "collapse")


func _update_vagrant_respawn(delta: float) -> void:
	# Sprint 21: 부랑자 리젠 규칙 (data/balance.json vagrant_respawn)
	#  - 낮·해질녘에만 진행, interval_sec(10초)마다 1명씩 보충
	#  - 전체 상한 cap_total(8명) · 캠프별 상한 cap_per_camp(4명, camp_radius 420px)
	#  - 열린 캠프를 번갈아 스폰, 캠프가 모두 막히면 fallback_interval_sec(20초)마다 떠돌이 방랑자가 본진 근처에 온다
	if phase != Phase.DAY and phase != Phase.DUSK_WARNING:
		return
	var vcfg: Dictionary = balance.data.get("vagrant_respawn", {}) if balance.data.get("vagrant_respawn", {}) is Dictionary else {}
	camp_respawn_timer -= delta
	if camp_respawn_timer > 0.0:
		return
	if count_units(Job.VAGRANT) >= int(vcfg.get("cap_total", 8)) + get_sotdae_vagrant_cap_bonus():
		camp_respawn_timer = 0.5
		return
	var open_camps: Array = []
	for ci in range(camps.size()):
		if is_camp_displaced(ci):
			continue
		var cx := float(camps[ci]["x"])
		var near := 0
		for u in units:
			if int(u["job"]) == Job.VAGRANT and absf(float(u["x"]) - cx) <= float(vcfg.get("camp_radius", 420.0)):
				near += 1
		if near < int(vcfg.get("cap_per_camp", 4)):
			open_camps.append(ci)
	if not open_camps.is_empty():
		var ci2 := int(open_camps[camp_spawn_toggle % open_camps.size()])
		camp_spawn_toggle += 1
		var off := float((camp_spawn_toggle % 3) - 1) * 34.0
		_spawn_unit(Job.VAGRANT, clampf(float(camps[ci2]["x"]) + off, world_min_x + 120.0, world_max_x - 120.0))
		camp_respawn_timer = float(vcfg.get("interval_sec", 10.0)) * get_sotdae_respawn_mult()
		return
	# 캠프가 모두 막혔을 때 — 떠돌이 방랑자 (리젠이 0이 되지 않게)
	camp_respawn_timer = float(vcfg.get("fallback_interval_sec", 20.0))
	var foff := float((camp_spawn_toggle % 2) * 2 - 1) * float(vcfg.get("fallback_offset", 120.0))
	camp_spawn_toggle += 1
	_spawn_unit(Job.VAGRANT, clampf(float(vcfg.get("fallback_x", float(town_center.get("x", 0.0)))) + foff, world_min_x + 120.0, world_max_x - 120.0))
	add_banner("떠돌이 방랑자가 마을에 찾아왔습니다 — 엽전 1닢으로 데려갈 수 있습니다", 2.4)


# ---------------- Sprint 14 seq 80: 숲(완충·벌목) · 기력 지점 · 밤 노출 · 후퇴선 ----------------
# ---------------- Sprint 16 (seq 88): 나무별 자연 방벽 감속(0.85, 비중첩) · 벌목 즉시 제거 ----------------
func _rebuild_tree_slow_index() -> void:
	# Sprint 30: 살아 있는 나무를 x 순 정렬 인덱스로 만든다 (벌목·로드 때만 재구성).
	var pairs: Array = []
	for t in trees:
		if bool(t.get("alive", true)):
			pairs.append([float(t["x"]), float(t.get("radius", 68.0)), float(t.get("slow_mult", 0.85))])
	pairs.sort_custom(func(a, b): return float(a[0]) < float(b[0]))
	var n := pairs.size()
	_tree_slow_idx_x.resize(n)
	_tree_slow_idx_r.resize(n)
	_tree_slow_idx_m.resize(n)
	var mr := 0.0
	for i in range(n):
		var pr: Array = pairs[i]
		_tree_slow_idx_x[i] = float(pr[0])
		_tree_slow_idx_r[i] = float(pr[1])
		_tree_slow_idx_m[i] = float(pr[2])
		if float(pr[1]) > mr:
			mr = float(pr[1])
	_tree_slow_idx_max_r = mr
	_tree_slow_idx_count = trees.size()
	_tree_slow_idx_dirty = false


func get_tree_slow_mult_at(x: float) -> float:
	# 살아 있는 나무의 줄기/수관 감속 범위 안이면 slow_mult(0.85)를 1회만 적용한다.
	# 나무 여러 그루의 범위가 겹쳐도 곱하지 않으므로 감속이 중첩되지 않는다.
	# Sprint 30: 성능 — 매 프레임 나무 전체(130여 그루)를 훑던 것을 정렬 인덱스 이진 탐색(O(log n))으로 바꿨다.
	if _tree_slow_idx_dirty or _tree_slow_idx_count != trees.size():
		_rebuild_tree_slow_index()
	var n := _tree_slow_idx_x.size()
	if n == 0:
		return 1.0
	var lo := 0
	var hi := n
	while lo < hi:
		var mid := (lo + hi) >> 1
		if _tree_slow_idx_x[mid] < x:
			lo = mid + 1
		else:
			hi = mid
	var mr := _tree_slow_idx_max_r
	var i := lo - 1
	while i >= 0 and x - _tree_slow_idx_x[i] <= mr:
		if absf(x - _tree_slow_idx_x[i]) <= _tree_slow_idx_r[i]:
			return _tree_slow_idx_m[i]
		i -= 1
	i = lo
	while i < n and _tree_slow_idx_x[i] - x <= mr:
		if absf(_tree_slow_idx_x[i] - x) <= _tree_slow_idx_r[i]:
			return _tree_slow_idx_m[i]
		i += 1
	return 1.0


func get_king_tree_slow_mult(px: float) -> float:
	# Sprint 23: 노루의 '숲 감속 무시' — 노루 탑승 중에는 세자가 나무 감속을 받지 않는다
	if current_mount == "noru" and bool(_mount_cfg("noru").get("ignore_forest_slow", false)):
		return 1.0
	return get_tree_slow_mult_at(px)


func get_tree_at(x: float, margin: float = 0.0, dispersed_only: bool = false) -> int:
	# 가까운(감속 범위 안) 나무 인덱스 — 분산 나무 상호작용·안내용
	for i in range(trees.size()):
		var t: Dictionary = trees[i]
		if dispersed_only and str(t.get("group", "")) != "":
			continue
		if absf(x - float(t["x"])) <= float(t.get("radius", 68.0)) + margin:
			return i
	return -1


func get_forest_slow_mult_at(x: float) -> float:
	# 호환용 별칭: 이제 감속은 숲 반경이 아니라 살아 있는 나무마다의 범위로 계산한다
	return get_tree_slow_mult_at(x)


func get_forest_at(x: float, margin: float = 0.0) -> int:
	for i in range(forests.size()):
		if absf(x - float(forests[i]["x"])) <= float(forests[i]["radius"]) + margin:
			return i
	return -1


func get_forest_guide_text(idx: int) -> String:
	if idx < 0 or idx >= forests.size():
		return ""
	var f: Dictionary = forests[idx]
	if bool(f.get("gone", false)):
		return "%s — 벌목되어 사라짐 · 나무 감속 범위 없음(적 이동 빨라짐) · %s 떠남" % [str(f["label"]), str(f.get("near_label", ""))]
	var bw := float(balance.get_value("builder_work", "cut_time_per_tree", 2.0))
	return "%s — 소나무 %d그루 · 각 나무 곁의 지상 도깨비 이동 x%.2f (%.0f%% 감속, 여러 나무가 겹쳐도 1회만)\n[엽전 떨어뜨리기]로 벌목 지시 (1닢=1그루, 목수 1명당 %.1f초/그루) · 베어낸 나무는 그루터기만 남고 감속 범위도 사라짐 · 모두 베면 %s 떠남!" % [
		str(f["label"]), int(f.get("trees_left", 0)), float(f.get("slow_mult", 0.85)), (1.0 - float(f.get("slow_mult", 0.85))) * 100.0,
		bw, str(f.get("near_label", "")),
	]


func get_tree_guide_text(t: Dictionary) -> String:
	if t.is_empty():
		return ""
	if not bool(t.get("alive", true)):
		return "벌목 터 — 풀밭이 된 %s 자리 (감속 범위 없음 · 사냥감이 오거나 논을 지을 수 있음)" % str(t.get("label", "소나무"))
	var thick_txt := "굵은 나무" if bool(t.get("thick", false)) else "얇은 나무"
	return "%s (%s) — 자연 방벽: 이 나무 곁의 지상 도깨비 이동 x%.2f (%.0f%% 감속 · 날도깨비 제외)\n나무 위 빈 엽전 슬롯에 %d닢을 채우면 목수가 와서 벱니다 · 베면 엽전 %d닢을 목수가 물고 돌아와 뱉습니다" % [
		str(t.get("label", "들소나무")), thick_txt, float(t.get("slow_mult", 0.85)), (1.0 - float(t.get("slow_mult", 0.85))) * 100.0,
		int(t.get("order_cost", 1)), int(t.get("yield_coins", 1)),
	]


func _make_cleared_lot(t: Dictionary) -> Dictionary:
	var lot := {"x": float(t["x"]), "tree_id": str(t.get("id", "")), "built": false, "constructing": false, "coins": 0, "build_work": 0.0, "build_sec": 0.0, "build_key": "", "build_target": 0, "assigned_builders": 0, "thick": bool(t.get("thick", false)), "wildlife": false}
	cleared_lots.append(lot)
	return lot


func _cut_next_tree_in_group(group_id: String, cutter_idx: int = -1) -> Dictionary:
	# 숲 군락에서 다음 살아 있는 나무 1그루를 베어낸다 — 감속 범위 즉시 소멸, 엽전은 목수가 물고 세자에게 전달
	for t in trees:
		if str(t.get("group", "")) == group_id and bool(t.get("alive", true)):
			t["alive"] = false
			_tree_slow_idx_dirty = true
			t["cleared"] = true
			t["cut_orders"] = 0
			t["cut_work"] = 0.0
			var y_coins := int(t.get("yield_coins", balance.get_value("trees", "yield_thin", 1)))
			total_tree_coins += y_coins
			if cutter_idx >= 0 and cutter_idx < units.size():
				_give_unit_coins(units[cutter_idx], y_coins, float(t["x"]))
			else:
				_spawn_coin_burst(y_coins, float(t["x"]), 44.0, "burst")
			_make_cleared_lot(t)
			_spawn_particles("build", float(t["x"]), 8)
			play_sfx("build")
			_autosave("tree_%s_cut" % str(t.get("id", "")))
			return t
	return {}


func _cut_tree(t: Dictionary, cutter_idx: int = -1) -> void:
	# Sprint 18: 나무 1그루 벌목 완료 — 목재 없음, 엽전(얇은 나무 1 · 굵은 나무 3)을 목수가 물고 전달, 감속 범위 즉시 제거, 자리는 풀밭 터가 된다
	if not bool(t.get("alive", true)):
		return
	t["alive"] = false
	_tree_slow_idx_dirty = true
	t["cleared"] = true
	t["cut_orders"] = 0
	t["cut_work"] = 0.0
	var y_coins := int(t.get("yield_coins", balance.get_value("trees", "yield_thin", 1)))
	total_tree_coins += y_coins
	if cutter_idx >= 0 and cutter_idx < units.size():
		_give_unit_coins(units[cutter_idx], y_coins, float(t["x"]))
	else:
		_spawn_coin_burst(y_coins, float(t["x"]), 44.0, "burst")
	_make_cleared_lot(t)
	_spawn_particles("build", float(t["x"]), 8)
	play_sfx("build")
	add_banner("%s 벌목 완료 — 엽전 %d닢은 목수가 세자 앞에서 뱉습니다 · 이 자리는 풀밭 터(사냥감·논 건설 가능)가 되었습니다" % [str(t.get("label", "들소나무")), y_coins], 2.8)
	_autosave("tree_%s_cut" % str(t.get("id", "")))


func _on_forest_tree_cut(f: Dictionary) -> void:
	# Sprint 18: 숲 군락 벌목 — 목재 없음. 벤 자리는 터가 되고, 모두 베면 완충 소멸 + 주변 캠프/행상인 떠남
	var tl := int(f.get("trees_left", 0))
	if tl <= 0:
		f["gone"] = true
		f["trees_left"] = 0
		f["cut_orders"] = 0
		for t in trees:
			if str(t.get("group", "")) == str(f.get("id", "")):
				t["alive"] = false
				t["cut_orders"] = 0
				t["cut_work"] = 0.0
		_tree_slow_idx_dirty = true
		add_banner("%s가 사라졌습니다! 숲 완충이 없어져 적이 더 빨리 다가옵니다" % str(f["label"]), 4.0)
		play_sfx("alert")
		if str(f.get("near_kind", "")) == "peddler":
			peddler_departed = true
			peddler["departed"] = true
			add_banner("행상인이 숲이 사라진 것을 보고 짐을 싸 떠났습니다! (행상인 봇짐 이용 불가 — 보부상은 본진에 상시 있음)", 4.0)
		elif str(f.get("near_kind", "")) == "camp":
			add_banner("서쪽 방랑자 캠프가 숲을 잃고 떠났습니다! (모집 중단)", 3.5)
		_autosave("forest_%s_gone" % str(f.get("id", "")))
		return
	if tl <= int(f.get("warn_at", 2)) and not bool(f.get("warned", false)):
		f["warned"] = true
		add_banner("⚠ %s가 거의 벌목되었습니다! 모두 베면 완충이 사라지고 %s도 떠납니다" % [str(f["label"]), str(f.get("near_label", ""))], 4.0)
		play_sfx("alert")
	else:
		add_banner("벌목 완료 — %s 소나무 %d그루 남음" % [str(f["label"]), tl], 2.2)


func _get_near_stamina_spot() -> int:
	for i in range(stamina_spots.size()):
		if absf(king_x - float(stamina_spots[i]["x"])) <= float(stamina_spots[i].get("radius", 90.0)):
			return i
	return -1


func get_stamina_guide_text() -> String:
	var base_r := float(balance.get_value("stamina", "base_regen_per_sec", 2.5))
	var spot_r := float(balance.get_value("stamina", "spot_regen_per_sec", 30.0))
	var near_i := _get_near_stamina_spot()
	if near_i != -1:
		return "기력 %d/%d · 지금 [%s] 안 — 기력 +%.0f/초 급속 회복!" % [int(mount_stamina), int(mount_max_stamina), str(stamina_spots[near_i]["label"]), spot_r]
	var best_d := INF
	var best_i := -1
	for i in range(stamina_spots.size()):
		var dd := absf(float(stamina_spots[i]["x"]) - king_x)
		if dd < best_d:
			best_d = dd
			best_i = i
	if best_i == -1:
		return "기력 %d/%d (기본 +%.1f/초)" % [int(mount_stamina), int(mount_max_stamina), base_r]
	var dir_txt := "◀" if float(stamina_spots[best_i]["x"]) < king_x else "▶"
	return "기력 %d/%d · 기본 +%.1f/초 · 다음 [%s] %dpx %s (가면 +%.0f/초)" % [
		int(mount_stamina), int(mount_max_stamina), base_r, str(stamina_spots[best_i]["label"]), int(best_d), dir_txt, spot_r,
	]


func is_king_exposed_at_night() -> bool:
	if phase != Phase.NIGHT:
		return false
	var margin := float(balance.get_value("night_exposure", "outside_margin", 60.0))
	if absf(king_x) < 200.0:
		return false
	var side := signf(king_x)
	return absf(king_x) > absf(_wall_x_for_side(side)) + margin


func get_dusk_return_info() -> Dictionary:
	# 해질녘 귀환: 가장 가까운 이정표(사용 가능하면) 또는 본진
	var best_x := float(town_center.get("x", 0.0))
	var best_label := "본진"
	var best_d := absf(king_x - best_x)
	for sp in signposts:
		var sx := float(sp["x"])
		var dd := absf(king_x - sx)
		if dd < best_d and signpost_cooldown <= 0.0:
			best_d = dd
			best_x = sx
			best_label = "이정표"
	return {"x": best_x, "label": best_label, "dist": int(absf(king_x - best_x)), "dir": "◀" if best_x < king_x else "▶"}


func get_peddler_active() -> bool:
	return not peddler.is_empty() and not peddler_departed


func get_builder_repair_mult() -> float:
	var mult := 1.0
	if shrine_blessing:
		mult *= float(balance.get_value("hidden_shrine", "builder_repair_mult", 1.25))
	if retreat_warning_timer > 0.0:
		mult *= float(balance.get_value("wall_defense", "builder_rush_mult", 1.6))
	return mult


func get_shrine_blessing_text() -> String:
	if not shrine_blessing:
		return "성황당 미방문"
	var dmg_pct := (float(balance.get_value("hidden_shrine", "permanent_damage_mult", 1.12)) - 1.0) * 100.0
	var rep_pct := (float(balance.get_value("hidden_shrine", "builder_repair_mult", 1.25)) - 1.0) * 100.0
	return "성황당 축복: 활잡이 공격 +%.0f%% · 목수 성벽 수리 +%.0f%% · 공격속도 향상" % [dmg_pct, rep_pct]


func get_variant_cfg(variant_id: String) -> Dictionary:
	# Sprint 30: 성능 — 도깨비 변종 설정을 1회 캐시 (매 도깨비·매 프레임 balance 조회 제거)
	if not _variant_cfg_cache_valid:
		var variants: Variant = balance.get_value("dokkaebi", "variants", {})
		_variant_cfg_cache = variants if variants is Dictionary else {}
		_variant_cfg_cache_valid = true
	return _variant_cfg_cache.get(variant_id, {})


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
	if statue_guard:
		m *= 1.15
	return m


func get_unit_cooldown_mult() -> float:
	var m := 1.0
	if shrine_blessing:
		m *= float(balance.get_value("hidden_shrine", "permanent_cooldown_mult", 0.9))
	if morale_timer > 0.0:
		m *= float(balance.get_value("hidden_shrine", "morale_cooldown_mult", 0.7))
	return m


# =========================================================
# Sprint 13: 섬 월드맵 · 조선소/배 수리 · 탐험 랜드마크 · 탈것 발견 · 물/날씨 · 횃불 · 안내
# =========================================================
func get_region_count() -> int:
	return (balance.data.get("regions", []) as Array).size()


func is_region_cleared() -> bool:
	return cleared_regions.has(region_idx)


func is_island_unlocked(idx: int) -> bool:
	var regs: Array = balance.data.get("regions", [])
	if idx < 0 or idx >= regs.size():
		return false
	var req := int(regs[idx].get("unlock_after_region", -1))
	if req < 0:
		return true
	return cleared_regions.has(req)


func is_ship_repaired() -> bool:
	if shipyard.is_empty():
		return false
	var stages: Array = shipyard.get("stages", [])
	return int(shipyard.get("stage", 0)) >= stages.size()


func get_island_status(idx: int) -> String:
	var regs: Array = balance.data.get("regions", [])
	if idx < 0 or idx >= regs.size():
		return "invalid"
	if idx == region_idx:
		return "current"
	if not is_island_unlocked(idx):
		return "locked"
	if not is_ship_repaired():
		return "need_ship"
	if not is_region_cleared():
		return "need_clear"
	return "available"


func get_island_status_label(idx: int) -> String:
	var regs: Array = balance.data.get("regions", [])
	if idx < 0 or idx >= regs.size():
		return ""
	match get_island_status(idx):
		"current":
			return "현재 위치"
		"available":
			return "출항 가능"
		"need_ship":
			return "배 수리 필요 (%d/%d)" % [int(shipyard.get("stage", 0)), (shipyard.get("stages", []) as Array).size()]
		"need_clear":
			return "이 섬 귀문 봉인 필요"
		"locked":
			return "잠김 — %s" % str(regs[idx].get("unlock_text", "조건 미충족"))
	return ""


func can_sail_to(idx: int) -> bool:
	return get_island_status(idx) == "available"


func get_campaign_cfg() -> Dictionary:
	var v: Variant = balance.data.get("campaign", {})
	return v if v is Dictionary else {}


func get_campaign_intro_text() -> String:
	return str(get_campaign_cfg().get("intro", ""))


func is_roadmap_node_done(node: Dictionary) -> bool:
	var kind := str(node.get("kind", "island"))
	if kind == "route":
		return hangang_route_passed or region_idx > 3
	var ridx := int(node.get("region_idx", 0))
	return cleared_regions.has(ridx) or region_idx > ridx


func is_roadmap_node_current(node: Dictionary) -> bool:
	var kind := str(node.get("kind", "island"))
	if kind == "route":
		return (not hangang_route_passed) and region_idx == 2 and is_region_cleared()
	var ridx := int(node.get("region_idx", 0))
	return ridx == region_idx and not cleared_regions.has(ridx)


func get_campaign_roadmap_text() -> String:
	var parts: Array = []
	for node in (get_campaign_cfg().get("roadmap", []) as Array):
		if not (node is Dictionary):
			continue
		var mark := ""
		if is_roadmap_node_done(node):
			mark = " [완료]"
		elif is_roadmap_node_current(node):
			mark = " [현재]"
		parts.append("%s %s%s" % [str(node.get("stage", "")), str(node.get("name", "")), mark])
	return "캠페인: " + " → ".join(PackedStringArray(parts))


func get_stage_hud_text() -> String:
	var reg := _get_region()
	var theme := str(reg.get("theme", ""))
	if theme != "":
		return "%s — %s · %s" % [str(reg.get("subtitle", "")), str(reg.get("name", "")), theme]
	return "%s — %s" % [str(reg.get("subtitle", "")), str(reg.get("name", ""))]


func get_title_intro_text() -> String:
	var intro := get_campaign_intro_text()
	if intro == "":
		intro = "정치세력에 밀려 유배도로 보내진 세자. 본토는 도깨비에게 잠식되어 폐허가 되었고, 세자가 다시 조선을 구하러 뱃길에 오릅니다."
	return intro


func _announce_stage_start() -> void:
	var cc := get_campaign_cfg()
	var txt := str(cc.get("stage0_banner", "제1단계 · 유배도 — 유배의 작은 섬에서 첫 불씨를 지펴라"))
	if region_idx > 0:
		var arr: Array = cc.get("stage_banners", [])
		if region_idx < arr.size() and str(arr[region_idx]) != "":
			txt = str(arr[region_idx])
	add_banner(txt, 5.0)
	# Sprint 35: 섬 시작 안내에 island_desc · unlock_features 연결
	show_island_entry_notice(region_idx)


func get_boarding_cfg() -> Dictionary:
	var v: Variant = balance.data.get("boarding", {})
	return v if v is Dictionary else {}


func get_boarding_limit_for_job(job: int) -> int:
	var bcfg := get_boarding_cfg()
	match job:
		Job.BUILDER: return int(bcfg.get("builders_max", 3))
		Job.ARCHER: return int(bcfg.get("archers_max", 4))
		Job.OFFICER: return int(bcfg.get("officers_max", 3))
	return 0


func get_boarding_roster() -> Dictionary:
	var bcfg := get_boarding_cfg()
	var builders := count_units(Job.BUILDER)
	var archers := count_units(Job.ARCHER)
	var officers := count_units(Job.OFFICER)
	var farmers := count_units(Job.FARMER)
	var bcap := int(bcfg.get("builders_max", 3))
	var acap := int(bcfg.get("archers_max", 4))
	var ocap := int(bcfg.get("officers_max", 3))
	var comp: Dictionary = bcfg.get("companions", {}) if bcfg.get("companions", {}) is Dictionary else {}
	return {
		"builders": {"available": builders, "board": mini(builders, bcap), "cap": bcap},
		"archers": {"available": archers, "board": mini(archers, acap), "cap": acap},
		"officers": {"available": officers, "board": mini(officers, ocap), "cap": ocap, "label": "분대"},
		"farmers": {"available": farmers, "board": 0, "cap": 0, "stays": bool(bcfg.get("farmers_stay", true))},
		"vagrants": count_units(Job.VAGRANT), "peasants": count_units(Job.PEASANT),
		"hermit": hermit_unlocked, "sapsal": has_sapsal,
		"hermit_label": str(comp.get("hermit", "은둔자 장수 동행")) if hermit_unlocked else "은둔자 장수 없음",
		"sapsal_label": str(comp.get("sapsal", "삽살개 동행")) if has_sapsal else "삽살개 없음",
	}


func get_boarding_summary_text() -> String:
	# Sprint 35B: 하단 승선 명단 — 의미 경계 3줄 고정(각 줄 폭 <= 371px < 라벨 560px)으로 단어 중간 자동 줄바꿈·우측 잘림 0
	var r := get_boarding_roster()
	return "승선 명단 — 목수 %d/%d · 활잡이 %d/%d · 무관 %d/%d분대\n%s · %s\n농민 %d명은 섬에 남아 농사 유지 (방랑자·백성 승선 제외)" % [
		int(r["builders"]["board"]), int(r["builders"]["cap"]), int(r["archers"]["board"]), int(r["archers"]["cap"]),
		int(r["officers"]["board"]), int(r["officers"]["cap"]), str(r["hermit_label"]), str(r["sapsal_label"]), int(r["farmers"]["available"])]


func _select_boarding_units() -> Array:
	# Sprint 22: 목수 3 · 활잡이 4 · 무관 3분대만 승선 (세자와 가까운 순). 농민·방랑자·백성은 섬에 남는다
	var picks: Array = []
	for job in [Job.BUILDER, Job.ARCHER, Job.OFFICER]:
		var cap := get_boarding_limit_for_job(job)
		var cand: Array = []
		for i in range(units.size()):
			if int(units[i]["job"]) == job:
				cand.append({"i": i, "d": absf(float(units[i]["x"]) - king_x)})
		cand.sort_custom(func(a, b): return float(a["d"]) < float(b["d"]))
		for ci in range(mini(cap, cand.size())):
			picks.append({"job": job})
	return picks


func _restore_boarding_units(picks: Array) -> void:
	var slot := 0
	for pk in picks:
		var jx := clampf(-160.0 + float(slot) * 46.0, world_min_x + 120.0, world_max_x - 120.0)
		_spawn_unit(int(pk["job"]), jx)
		slot += 1


func get_world_map_summary_text() -> String:
	var regs: Array = balance.data.get("regions", [])
	var parts: Array = []
	for i in range(regs.size()):
		var nm := str(regs[i].get("name", "제%d섬" % (i + 1)))
		parts.append("%s [%s]" % [nm, get_island_status_label(i)])
	var stages: Array = shipyard.get("stages", [])
	return "현재 섬: %s · %s 수리 %d/%d · 이 섬 귀문: %s\n%s" % [
		str(_get_region().get("name", "")), str(shipyard.get("ship_name", "판옥선")),
		int(shipyard.get("stage", 0)), stages.size(),
		"봉인 완료" if is_region_cleared() else "미봉인",
		" | ".join(PackedStringArray(parts)),
	]


func _mount_user_status(mount_id: String) -> String:
	if _is_mount_unlocked(mount_id):
		return "탑승"
	var ms := _get_mount_site_runtime(mount_id)
	if ms.is_empty() or not _is_mount_discovered(mount_id):
		return "미발견"
	if bool(ms.get("appearing", false)):
		return "강림 중"
	return "발견 (옥 %d/%d)" % [int(ms.get("paid_jades", 0)), int(ms.get("cost", 0))]


func get_exploration_summary_text() -> String:
	var stages: Array = shipyard.get("stages", [])
	var line3 := get_mount_roster_text() + " · " + ("삽살개: 동반" if has_sapsal else ("삽살개: 발견" if companion_discovered else "삽살개: 미발견"))
	if not hidden_pieces.is_empty():
		line3 += "\n" + get_hidden_piece_summary_text()
	if not region_landmark.is_empty():
		line3 += "\n랜드마크: %s — %s" % [str(region_landmark.get("label", "")), str(region_landmark.get("desc", ""))]
	if shrine_blessing:
		line3 += "\n" + get_shrine_blessing_text()
	line3 += "\n" + get_stamina_guide_text()
	var f_notes: Array = []
	for f in forests:
		f_notes.append("%s %d그루%s" % [str(f["label"]).substr(0, 3), int(f.get("trees_left", 0)), "(사라짐)" if bool(f.get("gone", false)) else ""])
	if not f_notes.is_empty():
		line3 += "\n숲 완충: " + " · ".join(PackedStringArray(f_notes))
	var dt_alive := 0
	var dt_total := 0
	for t in trees:
		if str(t.get("group", "")) == "":
			dt_total += 1
			if bool(t.get("alive", true)):
				dt_alive += 1
	if dt_total > 0:
		line3 += "\n분산 나무 %d/%d그루 생존 (곁의 지상 도깨비 x%.2f)" % [dt_alive, dt_total, float(tree_cfg.get("slow_mult", 0.85))]
	line3 += "\n석재 기술 %s · 보석 상자 %d/%d 개방 · 벌목 터 %d곳" % [
		"해금" if has_quarry_tech else "미해금", _opened_chests_count(), jade_chests.size(), cleared_lots.size(),
	]
	line3 += "\n" + get_gate_mission_text()
	line3 += "\n탐험 이벤트 %d/%d 완료 · 모닥불 사냥감 %d/%d 마리" % [get_exploration_events_completed_count(), exploration_events.size(), get_campfire_wildlife_count(), get_campfire_max_alive()]
	return "탐험 · 배 수리 %d/%d · 폐허 %s\n%s" % [
		int(shipyard.get("stage", 0)), stages.size(),
		"완료" if _is_landmark_opened("ruins") else "미발견", line3,
	]


func open_world_map() -> void:
	world_map_open = true
	_refresh_world_map()
	if world_map_overlay != null:
		world_map_overlay.visible = true


func close_world_map() -> void:
	world_map_open = false
	if world_map_overlay != null:
		world_map_overlay.visible = false


func toggle_world_map() -> void:
	if world_map_open:
		close_world_map()
	else:
		open_world_map()


func get_world_map_island_info(idx: int) -> Dictionary:
	# Sprint 35: world_map.island_desc + regions[idx].unlock_features (기존 데이터 그대로 노출)
	var regs: Array = balance.data.get("regions", []) if balance != null else []
	if idx < 0 or idx >= regs.size() or not (regs[idx] is Dictionary):
		return {}
	var reg: Dictionary = regs[idx]
	var wm_v: Variant = balance.data.get("world_map", {}) if balance != null else {}
	var wm: Dictionary = wm_v if wm_v is Dictionary else {}
	var descs: Array = wm.get("island_desc", []) if wm.get("island_desc", []) is Array else []
	var desc := str(descs[idx]) if idx < descs.size() else ""
	var feats: Array = []
	for f in (reg.get("unlock_features", []) as Array):
		var fs := str(f).strip_edges()
		if fs != "":
			feats.append(fs)
	var bp_v: Variant = reg.get("bg_profile", {})
	var bp: Dictionary = bp_v if bp_v is Dictionary else {}
	return {
		"index": idx,
		"name": str(reg.get("name", "제%d섬" % (idx + 1))),
		"island_name": str(reg.get("island_name", reg.get("name", ""))),
		"stage_label": str(reg.get("subtitle", "")),
		"desc": desc,
		"unlock_features": feats,
		"event_note": str(bp.get("event_note", "")),
	}


func get_island_entry_notice(idx: int) -> Dictionary:
	# Sprint 35: 섬 시작/상륙 안내 문구 — 기존 campaign.stage_banners + world_map.island_desc + unlock_features
	var info := get_world_map_island_info(idx)
	if info.is_empty():
		return {}
	var cc := get_campaign_cfg()
	var title := ""
	if idx == 0:
		title = str(cc.get("stage0_banner", ""))
	else:
		var arr: Array = cc.get("stage_banners", []) if cc.get("stage_banners", []) is Array else []
		if idx < arr.size():
			title = str(arr[idx])
	var desc := str(info.get("desc", ""))
	var feats: Array = info.get("unlock_features", [])
	var detail_lines: Array = []
	if desc != "":
		detail_lines.append(desc)
	if not feats.is_empty():
		detail_lines.append("해금: " + " · ".join(PackedStringArray(feats)))
	var all_lines: Array = []
	if title != "":
		all_lines.append(title)
	for dl in detail_lines:
		all_lines.append(str(dl))
	return {"index": idx, "title": title, "desc": desc, "unlock_features": feats, "detail_text": "\n".join(PackedStringArray(detail_lines)), "text": "\n".join(PackedStringArray(all_lines))}


func show_island_entry_notice(idx: int) -> void:
	# 섬 진입 안내 배너(상단 중앙) — 기존 배너·힌트와 겹치지 않게 둘을 잠시 숨기고 8초 후 자동 해제
	var notice := get_island_entry_notice(idx)
	if notice.is_empty():
		return
	island_entry_notice_region = idx
	island_entry_notice_text = str(notice["text"])
	island_entry_timer = float(balance.get_value("play_notify", "island_entry_sec", 8.0))
	if island_entry_title_label != null:
		island_entry_title_label.text = str(notice["title"])
	if island_entry_detail_label != null:
		island_entry_detail_label.text = str(notice["detail_text"])
	if island_entry_panel != null:
		island_entry_panel.visible = true
	if guide_label != null:
		guide_label.visible = false
	if banner_label != null:
		banner_label.visible = false
	if notify_label != null:
		notify_label.visible = false


func hide_island_entry_notice() -> void:
	island_entry_timer = 0.0
	if island_entry_panel != null:
		island_entry_panel.visible = false
	if guide_label != null:
		guide_label.visible = true
	if banner_label != null:
		banner_label.visible = true


func _refresh_world_map() -> void:
	var regs: Array = balance.data.get("regions", [])
	var islands: Array = []
	for i in range(regs.size()):
		var pos: Array = regs[i].get("map_pos", [200 + i * 200, 300])
		var info := get_world_map_island_info(i)
		islands.append({
			"index": i,
			"name": str(regs[i].get("island_name", regs[i].get("name", "섬"))),
			"full_name": str(regs[i].get("name", "")),
			"x": float(pos[0]) if pos.size() > 0 else 300.0,
			"y": float(pos[1]) if pos.size() > 1 else 300.0,
			"status": get_island_status(i),
			"status_label": get_island_status_label(i),
			"island_no": int(regs[i].get("island_no", i + 1)),
			"stage_label": str(regs[i].get("subtitle", "")),
			"desc": str(info.get("desc", "")),
			"unlock_features": info.get("unlock_features", []),
		})
	if world_map_canvas != null:
		world_map_canvas.islands = islands
		world_map_canvas.current_idx = region_idx
		world_map_canvas.roadmap_text = get_campaign_roadmap_text()
		world_map_canvas.queue_redraw()
	if world_map_summary_label != null:
		world_map_summary_label.text = get_world_map_summary_text()
	if boarding_label != null:
		boarding_label.text = get_boarding_summary_text()


func _on_world_map_island_pressed(idx: int) -> void:
	var regs: Array = balance.data.get("regions", [])
	if idx < 0 or idx >= regs.size():
		return
	if idx == region_idx:
		add_banner("현재 있는 섬입니다: %s" % str(regs[idx].get("name", "")), 2.0)
		return
	if can_sail_to(idx):
		sail_to_region(idx)
	else:
		add_banner("%s — %s" % [str(regs[idx].get("name", "")), get_island_status_label(idx)], 3.0)


func sail_to_region(idx: int) -> bool:
	if not can_sail_to(idx):
		return false
	var regs: Array = balance.data.get("regions", [])
	var from_idx := region_idx
	var from_name := str(_get_region().get("name", ""))
	var to_name := str(regs[idx].get("name", ""))
	var boarded := _select_boarding_units()
	var left_farmers := count_units(Job.FARMER)
	close_world_map()
	_init_world(idx, true)
	_restore_boarding_units(boarded)
	# Sprint 34A: 새 섬으로 이동 — 섬 전용/지연 배경 자산을 요청(캐시 유지)하고 짧은 진행률 표시를 띄운다
	var new_bg_assets := prefetch_bg_v2_for_region(idx)
	start_island_load_progress(idx, new_bg_assets)
	game_started = true
	var cc := get_campaign_cfg()
	var is_hangang := from_idx == 2 and idx == 3
	sailing_anim_timer = 4.5 if is_hangang else 2.2
	sailing_anim_from = from_idx
	sailing_anim_to = idx
	if is_hangang:
		hangang_route_passed = true
		add_banner("출항! 한강 뱃길 — %s" % str(cc.get("hangang_arrival_banner", "제4단계 · 한양 본토 상륙 — 폐허가 된 한양을 되찾으라")), 5.0)
	else:
		var sb_arr: Array = cc.get("stage_banners", [])
		var sb_txt := str(sb_arr[idx]) if idx < sb_arr.size() else ""
		if sb_txt != "":
			add_banner("출항! %s → %s 도착 · %s" % [from_name, to_name, sb_txt], 4.5)
		else:
			add_banner("출항! %s → %s 도착" % [from_name, to_name], 4.0)
	if left_farmers > 0:
		add_banner("%s · 농민 %d명은 이전 섬에 남아 농사를 유지합니다" % [banner_override_text, left_farmers], 5.0)
	# Sprint 35: 상륙 안내 — 해당 섬의 island_desc · unlock_features를 자연스럽게 표시
	show_island_entry_notice(idx)
	_autosave("sail_to_%s" % str(regs[idx].get("id", idx)))
	play_sfx("win")
	return true


func continue_after_victory() -> void:
	post_victory_explore = true
	if result_overlay != null:
		result_overlay.visible = false
	add_banner("계속 탐험할 수 있습니다 — 조선소(동쪽 포구)에서 판옥선을 수리하고 월드맵(M)으로 출항하세요!", 4.0)


func _on_result_primary_pressed() -> void:
	unlock_audio()
	if is_victory:
		if is_ship_repaired():
			if result_overlay != null:
				result_overlay.visible = false
			open_world_map()
		else:
			continue_after_victory()
			add_banner("조선소(동쪽 포구, x=1350)에서 [엽전 떨어뜨리기]로 판옥선을 수리하세요 (4+4+4=12엽전)", 4.0)
	else:
		restart_game()


func _is_landmark_opened(lm_id: String) -> bool:
	for lm in landmarks:
		if str(lm.get("id", "")) == lm_id:
			return bool(lm.get("opened", false))
	return false


func _get_landmark(lm_id: String) -> Dictionary:
	for lm in landmarks:
		if str(lm.get("id", "")) == lm_id:
			return lm
	return {}


func _open_landmark(lm: Dictionary) -> void:
	lm["opened"] = true
	lm["coins"] = 0
	var reward := str(lm.get("reward", ""))
	var cx := float(lm.get("x", 0.0))
	match reward:
		"ruins":
			has_protection_talisman = true
			_spawn_coin_burst(2, cx, 70.0, "burst")
			add_banner("폐허에서 옛 봉수대 유물을 찾았습니다! 보호 부적 1장 + 엽전 2닢(바닥)", 3.5)
		"stamina":
			mount_stamina_bonus += 20
			_apply_mount_stats(current_mount)
			add_banner("약수터에서 산삼을 캐냈습니다! 탈것 최대 기력 +20", 3.5)
		"beacon":
			add_banner("봉화대에 불을 밝혔습니다! 매 새벽 봉화 세금 +1엽전", 3.5)
		"lighthouse":
			has_protection_talisman = true
			add_banner("뱃길 등대를 밝혔습니다! 밤마다 뱃길이 빛나고 보호 부적 1장 획득", 3.5)
		"treasure":
			_spawn_coin_burst(3, cx, 80.0, "burst")
			has_protection_talisman = true
			add_banner("숨겨진 보물 상자를 열었습니다! 엽전 3닢(바닥) · 보호 부적 1장", 3.5)
	_spawn_particles("spark", cx, 18)
	play_sfx("build")
	_autosave("landmark_%s" % str(lm.get("id", "")))


func _get_mount_site_runtime(mount_id: String) -> Dictionary:
	for ms in _mount_sites_runtime:
		if str(ms.get("id", "")) == mount_id:
			return ms
	return {}


func _get_near_mount_site(radius: float) -> Dictionary:
	for ms in _mount_sites_runtime:
		if absf(king_x - float(ms.get("x", 0.0))) <= radius:
			return ms
	return {}


func _is_mount_discovered(mount_id: String) -> bool:
	if mount_id == "horse":
		return true
	if mount_id == "haetae":
		return haetae_discovered
	if mount_id == "bull":
		return bull_discovered
	if mount_id == "noru":
		return noru_discovered
	if mount_id == "tiger":
		return tiger_discovered
	return true


func _is_mount_unlocked(mount_id: String) -> bool:
	if mount_id == "horse":
		return true
	if mount_id == "haetae":
		return haetae_unlocked
	if mount_id == "bull":
		return bull_unlocked
	if mount_id == "noru":
		return noru_unlocked
	if mount_id == "tiger":
		return tiger_unlocked
	return false


func _set_mount_discovered(mount_id: String, value: bool) -> void:
	if mount_id == "haetae":
		haetae_discovered = value
	elif mount_id == "bull":
		bull_discovered = value
	elif mount_id == "noru":
		noru_discovered = value
	elif mount_id == "tiger":
		tiger_discovered = value


func _set_mount_unlocked(mount_id: String, value: bool) -> void:
	if mount_id == "haetae":
		haetae_unlocked = value
	elif mount_id == "bull":
		bull_unlocked = value
	elif mount_id == "noru":
		noru_unlocked = value
	elif mount_id == "tiger":
		tiger_unlocked = value


func _check_mount_discoveries() -> void:
	for ms in _mount_sites_runtime:
		var mid := str(ms["id"])
		if _is_mount_discovered(mid):
			continue
		if absf(king_x - float(ms["x"])) <= float(ms.get("discover_radius", 105.0)):
			_set_mount_discovered(mid, true)
			var req_gate_d := int(ms.get("required_small_gate_breached", 0))
			var gate_txt_d := " · 작은 귀문 %d곳 봉쇄" % req_gate_d if req_gate_d > 0 else ""
			add_banner("%s 발견! 옥 %d개를 바치면 %s 강림%s (좌하단 [봉헌] 버튼)" % [str(ms["label"]), int(ms["cost"]), _mount_label(mid), gate_txt_d], 3.8)
			play_sfx("gong_dawn")
			_spawn_particles("spark", float(ms["x"]), 16)
			_autosave("discover_%s" % mid)
	# Sprint 14: 삽살개 바위굴 발견
	if not companion_site.is_empty() and not companion_discovered:
		if absf(king_x - float(companion_site["x"])) <= float(companion_site.get("discover_radius", 100.0)):
			companion_discovered = true
			add_banner("%s 발견! 삽살개가 짖으며 반깁니다 — 엽전 %d닢을 바치면 동반자로 삼습니다" % [str(companion_site["label"]), int(companion_site["cost"])], 3.8)
			play_sfx("bark")
			_spawn_particles("spark", float(companion_site["x"]), 14)
			_autosave("discover_sapsal")


func _try_bribe_with_coin(cx: float, coin: Dictionary) -> bool:
	# Sprint 14: 엽전 뇌물 — 근처 도깨비(어보도둑 제외)가 엽전을 주우러 가 잠시 물러난다
	if dokkaebis.is_empty():
		return false
	var bcfg: Dictionary = balance.data.get("bribe", {})
	var radius := float(bcfg.get("radius", 170.0))
	var max_t := int(bcfg.get("max_targets", 2))
	var candidates: Array = []
	for i in range(dokkaebis.size()):
		var e: Dictionary = dokkaebis[i]
		if bool(e.get("bribed", false)):
			continue
		if bool(get_variant_cfg(str(e.get("variant", "normal"))).get("bribe_immune", false)):
			continue
		if bool(e.get("carrying_seal", false)):
			continue
		var dd := absf(float(e["x"]) - cx)
		if dd <= radius:
			candidates.append({"i": i, "d": dd})
	if candidates.is_empty():
		return false
	candidates.sort_custom(func(a, b): return float(a["d"]) < float(b["d"]))
	var applied := 0
	for ci in range(mini(max_t, candidates.size())):
		var e2: Dictionary = dokkaebis[int(candidates[ci]["i"])]
		e2["bribed"] = true
		e2["bribe_state"] = "to_coin"
		e2["bribe_x"] = cx
		e2["thief_windup"] = 0.0
		applied += 1
	if applied > 0:
		coin["claimed"] = true
		bribes_used += 1
		dokkaebis_bribed += applied
		add_banner("뇌물 성공! 도깨비 %d마리가 엽전을 주우러 가 잠시 물러납니다" % applied, 2.5)
		play_sfx("coin")
		_spawn_particles("coin", cx, 6)
		return true
	return false


func get_small_gates_destroyed_count() -> int:
	var c := 0
	for g in small_gates:
		if bool(g.get("destroyed", false)):
			c += 1
	return c


func _get_mount_site_remaining(mount_id: String) -> int:
	# Sprint 19: 남은 봉헌 옥 수 (슬롯 채우기) = cost - paid_jades
	var ms := _get_mount_site_runtime(mount_id)
	if ms.is_empty():
		return 0
	return maxi(0, int(ms.get("cost", 0)) - int(ms.get("paid_jades", 0)))


func get_mount_site_lock_reason(mount_id: String) -> String:
	# Sprint 19: 영수 후반 획득 조건 — 발견 + 본진 단계 + 작은 귀문 봉쇄
	var ms := _get_mount_site_runtime(mount_id)
	if ms.is_empty():
		return ""
	if not _is_mount_discovered(mount_id):
		return "발견 전"
	var req_tier := int(ms.get("required_town_tier", 0))
	if get_town_tier() < req_tier:
		return "본진 %d단계 필요" % req_tier
	if bool(ms.get("requires_hangang", false)) and not hangang_route_passed:
		return "한강 뱃길 이후 필요"
	var req_gate := int(ms.get("required_small_gate_breached", 0))
	var breached := get_small_gates_destroyed_count()
	if breached < req_gate:
		return "작은 귀문 %d곳 봉쇄 필요 (현재 %d곳)" % [req_gate, breached]
	return ""


func _can_offer_jade_at_mount_site(mount_id: String) -> bool:
	var ms := _get_mount_site_runtime(mount_id)
	if ms.is_empty():
		return false
	if not _is_mount_discovered(mount_id) or _is_mount_unlocked(mount_id):
		return false
	if bool(ms.get("appearing", false)):
		return false
	if get_mount_site_lock_reason(mount_id) != "":
		return false
	return get_total_jades() >= 1 and _get_mount_site_remaining(mount_id) > 0


func _can_pay_mount_site(mount_id: String) -> bool:
	return _can_offer_jade_at_mount_site(mount_id)


func offer_jade_to_mount_site(mount_id: String) -> bool:
	# Sprint 19: 옥 1개를 제단 슬롯에 채운다 (빈 옥 슬롯 → 옥 결정, 슬롯 비행 연출 재활용)
	var ms := _get_mount_site_runtime(mount_id)
	if ms.is_empty():
		return false
	if not _can_offer_jade_at_mount_site(mount_id):
		return false
	if not spend_jades(1):
		return false
	ms["paid_jades"] = int(ms.get("paid_jades", 0)) + 1
	var mx := float(ms.get("x", king_x))
	_spawn_slot_fly(king_x, mx, 1, "jade")
	_spawn_particles("jade", mx, 8)
	play_sfx("coin")
	var paid := int(ms["paid_jades"])
	var cost := int(ms.get("cost", 0))
	if paid >= cost:
		_begin_mount_appearance(mount_id)
	else:
		add_banner("%s 봉헌 %d/%d — 옥 슬롯이 채워집니다 (남은 옥 %d개)" % [str(ms.get("label", "")), paid, cost, cost - paid], 2.4)
		_autosave("offer_%s_%d" % [mount_id, paid])
	return true


func _begin_mount_appearance(mount_id: String) -> void:
	# Sprint 19: 등장 이벤트 시작 — 해태는 땅이 갈라지며 솟아오름(emerge), 청룡은 하늘에서 내려옴(descend)
	var ms := _get_mount_site_runtime(mount_id)
	if ms.is_empty():
		return
	ms["appearing"] = true
	ms["appear_t"] = 0.0
	ms["fx_stage"] = 0
	ms["appear_sec"] = maxf(0.5, float(ms.get("appear_sec", 3.0)))
	var mx := float(ms.get("x", king_x))
	var style := str(ms.get("appear_style", "emerge"))
	shake_timer = maxf(shake_timer, 0.6)
	play_sfx("gong_dawn")
	if style == "descend":
		_spawn_particles("cloud", mx, 18)
		add_banner("%s — 하늘이 어두워지고 구름이 몰려듭니다…" % str(ms.get("label", "")), 1.8)
	else:
		_spawn_particles("dust", mx, 18)
		_spawn_particles("rock", mx, 10)
		add_banner("%s — 제단 아래 땅이 갈라지기 시작합니다…" % str(ms.get("label", "")), 1.8)


var mount_call_count := 0


func _update_mount_habitat_cues(delta: float) -> void:
	# Sprint 30 (34번): 아직 발견하지 못한 탈것 서식지 — call_radius 안에 들면 울음소리(소리 단서)가 6.5초마다 들린다
	for ms in _mount_sites_runtime:
		var mid := str(ms["id"])
		if _is_mount_discovered(mid):
			continue
		var ct := float(ms.get("call_timer", 0.0)) - delta
		if ct > 0.0:
			ms["call_timer"] = ct
			continue
		if absf(king_x - float(ms["x"])) <= float(ms.get("call_radius", 1500.0)):
			ms["call_timer"] = 6.5
			mount_call_count += 1
			var sname := str(ms.get("habitat_sfx", ""))
			if sname != "":
				play_sfx(sname)
			_spawn_particles("spark", float(ms["x"]), 4)
		else:
			ms["call_timer"] = 0.0


func get_mount_waystones(mount_id: String) -> Array:
	# Sprint 30 (34번): 서식지로 이어지는 접근 이정표 돌탑 3기 위치 (본진 쪽 → 서식지 순)
	var ms := _get_mount_site_runtime(mount_id)
	if ms.is_empty():
		return []
	var mx := float(ms["x"])
	var inward := -1.0 if mx < 0.0 else 1.0
	var out: Array = []
	for k in range(3):
		out.append(mx - inward * (1500.0 - float(k) * 500.0))
	return out


func _update_mount_appearances(delta: float) -> void:
	for ms in _mount_sites_runtime:
		if not bool(ms.get("appearing", false)):
			continue
		var mid := str(ms["id"])
		var mx := float(ms.get("x", 0.0))
		var dur := maxf(0.5, float(ms.get("appear_sec", 3.0)))
		ms["appear_t"] = float(ms.get("appear_t", 0.0)) + delta
		var t := float(ms["appear_t"])
		var p := clampf(t / dur, 0.0, 1.0)
		var style := str(ms.get("appear_style", "emerge"))
		var stage := int(ms.get("fx_stage", 0))
		if style == "descend":
			if stage == 0 and p >= 0.22:
				ms["fx_stage"] = 1
				play_sfx("cannon")
				_spawn_particles("spark", mx, 14)
				add_banner("천둥이 칩니다! 구름을 가르고 무언가 내려옵니다…", 1.8)
				shake_timer = maxf(shake_timer, 0.35)
			elif stage == 1 and p >= 0.55:
				ms["fx_stage"] = 2
				_spawn_particles("cloud", mx, 14)
				play_sfx("hit")
				shake_timer = maxf(shake_timer, 0.3)
			elif stage == 2 and p >= 0.82:
				ms["fx_stage"] = 3
				_spawn_particles("spark", mx, 26)
				play_sfx("gong_dawn")
		else:
			if stage == 0 and p >= 0.22:
				ms["fx_stage"] = 1
				play_sfx("build")
				_spawn_particles("rock", mx, 16)
				_spawn_particles("dust", mx, 16)
				add_banner("땅이 갈라지고 돌조각이 튀어 오릅니다!", 1.8)
				shake_timer = maxf(shake_timer, 0.35)
			elif stage == 1 and p >= 0.55:
				ms["fx_stage"] = 2
				_spawn_particles("dust", mx, 18)
				play_sfx("hit")
				shake_timer = maxf(shake_timer, 0.3)
			elif stage == 2 and p >= 0.82:
				ms["fx_stage"] = 3
				_spawn_particles("spark", mx, 26)
				play_sfx("gong_dawn")
		if t >= dur:
			_finish_mount_appearance(mid)


func _finish_mount_appearance(mount_id: String) -> void:
	var ms := _get_mount_site_runtime(mount_id)
	if ms.is_empty():
		return
	ms["appearing"] = false
	ms["appear_t"] = 0.0
	ms["fx_stage"] = 0
	ms["coins"] = 0
	_unlock_mount(mount_id)


func _unlock_mount(mount_id: String) -> void:
	_set_mount_unlocked(mount_id, true)
	var ms := _get_mount_site_runtime(mount_id)
	var mx := float(ms.get("x", king_x)) if not ms.is_empty() else king_x
	if not ms.is_empty():
		ms["coins"] = 0
	# Sprint 19: 등장 이벤트 완료 → 해금과 동시에 자동 탑승
	_apply_mount_stats(mount_id)
	shake_timer = maxf(shake_timer, 0.4)
	_spawn_particles("spark", mx, 30)
	var sp_txt := str(balance.data.get("mounts", {}).get(mount_id, {}).get("special", "특수능력"))
	add_banner("%s 세자가 %s에 올라탔습니다 — 특수능력: %s" % [str(ms.get("appear_banner", "영수 강림!")), _mount_label(mount_id), sp_txt], 4.2)
	play_sfx("win")
	_autosave("unlock_%s" % mount_id)


func _pay_mount_site(mount_id: String) -> bool:
	# Sprint 19: 남은 옥 슬롯을 한 번에 채워 봉헌 (한 개씩은 offer_jade_to_mount_site)
	var ms := _get_mount_site_runtime(mount_id)
	if ms.is_empty():
		return false
	if not _can_offer_jade_at_mount_site(mount_id):
		return false
	var rem := _get_mount_site_remaining(mount_id)
	if get_total_jades() < rem:
		return false
	for _i in range(rem):
		if not offer_jade_to_mount_site(mount_id):
			break
		if bool(ms.get("appearing", false)):
			return true
	return bool(ms.get("appearing", false)) or _is_mount_unlocked(mount_id)


func recruit_hermit() -> bool:
	# 은둔자 장수: 옥을 바치면 궁장이 '장수'로 각성 (Sprint 29: 궁장이 없는 섬에서는 비용을 받지 않고 거부)
	if not bool(general_present):
		return false
	if hermit.is_empty() or hermit_unlocked:
		return false
	var cost := int(hermit.get("cost", 3))
	if not spend_jades(cost):
		return false
	hermit_unlocked = true
	hermit["opened"] = true
	add_banner("은둔자 장수가 합류했습니다! 장군이 각성 — 공격력 x%.1f · 사거리 +%.0f" % [float(hermit.get("general_damage_mult", 1.6)), float(hermit.get("general_range_bonus", 80.0))], 4.0)
	_spawn_particles("spark", float(hermit.get("x", king_x)), 18)
	play_sfx("win")
	_autosave("recruit_hermit")
	return true


func pray_statue(idx: int) -> bool:
	# 석상 버프: 옥을 바치면 영구 효과
	if idx < 0 or idx >= stone_statues.size():
		return false
	var st: Dictionary = stone_statues[idx]
	if bool(st.get("opened", false)):
		return false
	var cost := int(st.get("cost", 2))
	if not spend_jades(cost):
		return false
	st["opened"] = true
	if str(st.get("buff", "")) == "unit_damage":
		statue_guard = true
	elif str(st.get("buff", "")) == "farm_income":
		statue_harvest = true
	add_banner("%s 봉헌 완료! %s" % [str(st["label"]), str(st.get("desc", ""))], 3.5)
	_spawn_particles("spark", float(st.get("x", king_x)), 16)
	play_sfx("build")
	_autosave("pray_%s" % str(st.get("id", idx)))
	return true


func _get_near_signpost() -> int:
	for i in range(signposts.size()):
		if absf(king_x - float(signposts[i].get("x", 0.0))) <= signpost_radius:
			return i
	return -1


func use_signpost_return() -> bool:
	if _get_near_signpost() == -1 or signpost_cooldown > 0.0:
		return false
	signpost_cooldown = float(balance.get_value("movement", "signpost_return_cooldown_sec", 15.0))
	king_x = clampf(float(town_center.get("x", 0.0)), world_min_x + 40.0, world_max_x - 40.0)
	move_hold_time = 0.0
	add_banner("이정표를 따라 본진으로 귀환했습니다", 2.0)
	play_sfx("build")
	return true


# ---------------- 물 / 날씨 / 파문 ----------------
func is_raining() -> bool:
	return weather_today == "rain" and rain_intensity > 0.02


func _roll_weather_for_day() -> void:
	weather_forced = ""
	if is_winter():
		weather_today = "clear"
		rain_timer = 0.0
		rain_intensity = 0.0
		return
	var season := get_season_name()
	var chances: Dictionary = balance.get_value("weather", "rain_chance", {})
	var chance := float(chances.get(season, 0.25))
	if randf() < chance:
		weather_today = "rain"
		rain_timer = randf_range(float(balance.get_value("weather", "rain_min_sec", 28.0)), float(balance.get_value("weather", "rain_max_sec", 48.0)))
		rain_ripple_timer = 0.0
	else:
		weather_today = "clear"
		rain_timer = 0.0


func force_weather(kind: String) -> void:
	weather_forced = kind
	if kind == "rain":
		weather_today = "rain"
		rain_timer = 60.0
		rain_intensity = 1.0
		rain_ripple_timer = 0.0
	else:
		weather_today = "clear"
		rain_timer = 0.0
		rain_intensity = 0.0


func spawn_water_ripple(world_x: float, max_radius: float = -1.0, life: float = -1.0) -> void:
	var max_r := max_radius
	if max_r <= 0.0:
		max_r = randf_range(float(balance.get_value("water", "ripple_min_radius", 26.0)), float(balance.get_value("water", "ripple_max_radius", 62.0)))
	var lf := life
	if lf <= 0.0:
		lf = randf_range(1.1, 1.7)
	water_ripples.append({"x": world_x, "age": 0.0, "life": lf, "max_radius": max_r})
	var cap := int(balance.get_value("weather", "rain_max_ripples", 22))
	while water_ripples.size() > cap:
		water_ripples.remove_at(0)


func get_ripple_radius(r: Dictionary) -> float:
	var t := clampf(float(r.get("age", 0.0)) / maxf(0.05, float(r.get("life", 1.0))), 0.0, 1.0)
	return float(r.get("max_radius", 40.0)) * (0.15 + 0.85 * t)


func update_weather_water(delta: float) -> void:
	water_time += delta
	var ramp := maxf(0.1, float(balance.get_value("weather", "rain_ramp_sec", 1.6)))
	if weather_today == "rain":
		if weather_forced != "rain":
			rain_timer -= delta
			if rain_timer <= 0.0:
				weather_today = "clear"
		if weather_today == "rain":
			rain_intensity = minf(1.0, rain_intensity + delta / ramp)
		else:
			rain_intensity = maxf(0.0, rain_intensity - delta / (ramp * 1.6))
	else:
		rain_intensity = maxf(0.0, rain_intensity - delta / (ramp * 1.6))
	if is_raining():
		rain_ripple_timer -= delta
		var interval := maxf(0.03, float(balance.get_value("weather", "rain_ripple_interval", 0.11)))
		var cam_center := cam.position.x if cam != null else king_x
		var guard := 0
		while rain_ripple_timer <= 0.0 and guard < 8:
			rain_ripple_timer += interval
			spawn_water_ripple(cam_center + randf_range(-620.0, 620.0))
			guard += 1
	else:
		rain_ripple_timer = 0.0
	for i in range(water_ripples.size() - 1, -1, -1):
		water_ripples[i]["age"] = float(water_ripples[i]["age"]) + delta
		if float(water_ripples[i]["age"]) >= float(water_ripples[i]["life"]):
			water_ripples.remove_at(i)
	_update_fish_jumps(delta)


func spawn_fish_jump(world_x: float) -> Dictionary:
	var life := float(balance.get_value("background", "fish_jump_life", 0.9))
	var dir := 1.0 if int(absf(world_x)) % 2 == 0 else -1.0
	var fj := {"x": world_x, "age": 0.0, "life": life, "dir": dir}
	fish_jumps.append(fj)
	spawn_water_ripple(world_x, 34.0, life)
	if fish_jumps.size() > 6:
		fish_jumps.remove_at(0)
	return fj


func _update_fish_jumps(delta: float) -> void:
	var bg: Dictionary = balance.data.get("background", {})
	fish_jump_timer -= delta
	if fish_jump_timer <= 0.0:
		fish_jump_timer = randf_range(float(bg.get("fish_jump_min_sec", 3.5)), float(bg.get("fish_jump_max_sec", 8.0)))
		var base_x := cam.position.x if cam != null else king_x
		spawn_fish_jump(clampf(base_x + randf_range(-520.0, 520.0), world_min_x + 60.0, world_max_x - 60.0))
	for i in range(fish_jumps.size() - 1, -1, -1):
		fish_jumps[i]["age"] = float(fish_jumps[i]["age"]) + delta
		if float(fish_jumps[i]["age"]) >= float(fish_jumps[i]["life"]):
			fish_jumps.remove_at(i)


func get_water_reflection_sources() -> Array:
	var out: Array = []
	var cam_x: float = cam.position.x if cam != null else king_x
	out.append({"kind": "sky", "x": cam_x + 230.0, "width": 180.0, "height": 40.0, "color": Color(0.92, 0.92, 0.80)})
	var tc := float(town_center.get("x", 0.0))
	var t_tier := get_town_tier()
	out.append({"kind": "town", "x": tc, "width": 96.0 if t_tier >= 2 else 40.0, "height": 80.0 if t_tier >= 2 else 30.0, "color": Color(0.34, 0.26, 0.24)})
	for w in walls:
		if int(w["tier"]) >= 1:
			var hh := 52.0 if int(w["tier"]) == 1 else (74.0 if int(w["tier"]) == 2 else 98.0)
			out.append({"kind": "wall", "x": float(w["x"]), "width": 34.0, "height": hh, "color": Color(0.56, 0.56, 0.58) if int(w["tier"]) >= 2 else Color(0.52, 0.38, 0.22)})
	for t in towers:
		if int(t["tier"]) >= 1:
			out.append({"kind": "tower", "x": float(t["x"]), "width": 26.0, "height": 90.0, "color": Color(0.46, 0.34, 0.20)})
	out.append({"kind": "prince", "x": king_x, "width": 26.0, "height": 70.0, "color": Color(0.24, 0.38, 0.68)})
	if not shipyard.is_empty():
		var ship_h := 44.0 + float(int(shipyard.get("stage", 0))) * 16.0
		out.append({"kind": "ship", "x": float(shipyard["x"]), "width": 70.0, "height": ship_h, "color": Color(0.36, 0.26, 0.16)})
	for p in portals:
		if not p.get("destroyed", false):
			out.append({"kind": "portal", "x": float(p["x"]), "width": 40.0, "height": 100.0, "color": Color(0.62, 0.24, 0.78)})
	# Sprint 14: 반사 대상 확대 — 화차·논·외곽 전초·탐험 랜드마크·성황당·보부상·들판 동물
	for fc in fire_carts:
		if int(fc["tier"]) > 0:
			out.append({"kind": "firecart", "x": float(fc["x"]), "width": 34.0, "height": 46.0, "color": Color(0.46, 0.30, 0.16)})
	for fp in farm_plots:
		if fp.get("built", false):
			out.append({"kind": "farm", "x": float(fp["x"]), "width": 52.0, "height": 18.0, "color": Color(0.30, 0.52, 0.36)})
	for op in outposts:
		if op.get("built", false):
			out.append({"kind": "outpost", "x": float(op["x"]), "width": 34.0, "height": 70.0, "color": Color(0.48, 0.42, 0.34)})
	for lm in landmarks:
		if lm.get("opened", false):
			out.append({"kind": "landmark", "x": float(lm["x"]), "width": 36.0, "height": 60.0, "color": Color(0.44, 0.42, 0.40)})
	if not hidden_shrine.is_empty() and bool(hidden_shrine.get("opened", false)):
		out.append({"kind": "shrine", "x": float(hidden_shrine["x"]), "width": 36.0, "height": 52.0, "color": Color(0.90, 0.70, 0.44)})
	if not peddler.is_empty():
		out.append({"kind": "peddler", "x": float(peddler["x"]), "width": 22.0, "height": 40.0, "color": Color(0.56, 0.32, 0.62)})
	for wl in wildlife:
		out.append({"kind": "wildlife", "x": float(wl["x"]), "width": 16.0, "height": 20.0, "color": Color(0.62, 0.48, 0.30)})
	if are_torches_lit():
		for tr in get_torches():
			var tc2 := Color(1.0, 0.62, 0.24)
			if str(tr["kind"]) == "purple":
				tc2 = Color(0.72, 0.36, 0.92)
			elif str(tr["kind"]) == "jade":
				tc2 = Color(0.36, 0.86, 0.82)
			out.append({"kind": "torch", "x": float(tr["x"]), "width": 20.0, "height": 54.0, "color": tc2})
	return out


# ---------------- 밤 횃불 조명 ----------------
func are_torches_lit() -> bool:
	if phase == Phase.NIGHT:
		return true
	if phase == Phase.DUSK_WARNING and phase_timer <= float(balance.get_value("weather", "dusk_torch_lead_sec", 6.0)):
		return true
	return false


func get_torches() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var tc := float(town_center.get("x", 0.0))
	if get_town_tier() >= 2:
		out.append({"x": tc - 58.0, "y": ground_y - 72.0, "kind": "warm", "size": 1.0})
		out.append({"x": tc + 58.0, "y": ground_y - 72.0, "kind": "warm", "size": 1.0})
	else:
		out.append({"x": tc, "y": ground_y - 30.0, "kind": "camp", "size": 1.4})
	for w in walls:
		if int(w["tier"]) >= 1:
			var h := 60.0 if int(w["tier"]) == 1 else (78.0 if int(w["tier"]) == 2 else 102.0)
			out.append({"x": float(w["x"]) + 20.0, "y": ground_y - h, "kind": "warm", "size": 1.0})
	for t in towers:
		if int(t["tier"]) >= 1:
			var th := 96.0 if int(t["tier"]) == 1 else 112.0
			out.append({"x": float(t["x"]), "y": ground_y - th - 20.0, "kind": "warm", "size": 1.0})
	for p in portals:
		if not p.get("destroyed", false):
			out.append({"x": float(p["x"]) - 30.0, "y": ground_y - 108.0, "kind": "purple", "size": 1.0})
			out.append({"x": float(p["x"]) + 30.0, "y": ground_y - 108.0, "kind": "purple", "size": 1.0})
	for sg in small_gates:
		if not bool(sg.get("destroyed", false)):
			out.append({"x": float(sg["x"]) - 20.0, "y": ground_y - 70.0, "kind": "purple", "size": 0.9})
			out.append({"x": float(sg["x"]) + 20.0, "y": ground_y - 70.0, "kind": "purple", "size": 0.9})
	for ev in exploration_events:
		var evk := str(ev.get("kind", ""))
		if evk == "abandoned_shrine" or evk == "peddler_camp" or evk == "npc_help":
			out.append({"x": float(ev["x"]), "y": ground_y - 36.0, "kind": "warm", "size": 0.9})
	if not island_jade_site.is_empty() and not bool(island_jade_site.get("opened", false)):
		out.append({"x": float(island_jade_site["x"]), "y": ground_y - 34.0, "kind": "warm", "size": 0.95})
	for iev_t in island_events:
		if not bool(iev_t.get("completed", false)):
			out.append({"x": float(iev_t["x"]), "y": ground_y - 36.0, "kind": "warm", "size": 0.85})
	if not shipyard.is_empty():
		out.append({"x": float(shipyard["x"]) - 52.0, "y": ground_y - 58.0, "kind": "warm", "size": 1.1})
		out.append({"x": float(shipyard["x"]) + 64.0, "y": ground_y - 40.0, "kind": "warm", "size": 0.9})
	for ms in _mount_sites_runtime:
		out.append({"x": float(ms["x"]), "y": ground_y - 56.0, "kind": "jade" if str(ms["id"]) == "cheongryong" else "warm", "size": 1.0})
	for lm in landmarks:
		if lm.get("opened", false):
			out.append({"x": float(lm["x"]), "y": ground_y - 54.0, "kind": "warm", "size": 1.0})
	for sp in signposts:
		out.append({"x": float(sp["x"]) + 12.0, "y": ground_y - 58.0, "kind": "warm", "size": 0.8})
	for op in outposts:
		if op.get("built", false):
			out.append({"x": float(op["x"]), "y": ground_y - 78.0, "kind": "warm", "size": 1.1})
	for ci in range(camps.size()):
		if not is_camp_displaced(ci):
			out.append({"x": float(camps[ci]["x"]), "y": ground_y - 26.0, "kind": "camp", "size": 1.0})
	if not companion_site.is_empty() and companion_discovered:
		out.append({"x": float(companion_site["x"]), "y": ground_y - 40.0, "kind": "warm" if has_sapsal else "jade", "size": 0.9})
	return out


func get_torch_flicker(idx: int, t: float = -1.0) -> float:
	var tt := anim_time if t < 0.0 else t
	var s := sin(tt * 9.3 + float(idx) * 1.7) * 0.55 + sin(tt * 17.1 + float(idx) * 0.9) * 0.30 + sin(tt * 3.7 + float(idx)) * 0.15
	return clampf(0.5 + 0.5 * s, 0.0, 1.0)


func get_torch_light_level(idx: int, t: float = -1.0) -> float:
	if not are_torches_lit():
		return 0.0
	return 0.55 + 0.45 * get_torch_flicker(idx, t)


# ---------------- 보부상 / 근접 안내 ----------------
func is_near_peddler() -> bool:
	if peddler.is_empty() or not game_started or not get_peddler_active():
		return false
	return absf(king_x - float(peddler.get("x", 910.0))) <= float(balance.get_value("peddler", "guide_radius", 160.0))


func get_peddler_remaining_today() -> int:
	return maxi(0, int(peddler.get("daily_limit", 3)) - int(peddler.get("purchases_today", 0)))


func get_peddler_odds_text() -> String:
	var table: Array = balance.get_value("peddler", "loot_table", [])
	var total := 0.0
	for e in table:
		total += float(e.get("weight", 0))
	if total <= 0.0:
		return ""
	var parts: Array = []
	for e in table:
		var pct := float(e.get("weight", 0)) / total * 100.0
		parts.append("%s %.0f%%" % [str(e.get("label", e.get("id", ""))), pct])
	return " · ".join(PackedStringArray(parts))


func get_peddler_bubble_text() -> String:
	if peddler.is_empty() or not is_near_peddler():
		return ""
	var cost := int(peddler.get("cost", 3))
	if int(peddler.get("purchases_today", 0)) >= int(peddler.get("daily_limit", 3)):
		return "오늘은 장사 끝!"
	if float(peddler.get("cooldown_left", 0.0)) > 0.0:
		return "잠시 후 또 오세요 (%.0f초)" % float(peddler["cooldown_left"])
	if king_coins + int(peddler.get("coins", 0)) < cost:
		return "봇짐 %d엽전! 엽전이 모자라요" % cost
	return "봇짐 %d엽전! 엽전 떨어뜨리기 or 버튼" % cost


func get_peddler_guide_text() -> String:
	if not is_near_peddler():
		return ""
	var cost := int(peddler.get("cost", 3))
	var ev := get_peddler_expected_value()
	var rem := get_peddler_remaining_today()
	var cd := float(peddler.get("cooldown_left", 0.0))
	var cd_txt := "준비됨" if cd <= 0.0 else "%.0f초 후" % cd
	var paid := int(peddler.get("coins", 0))
	return "보부상 봇짐 — 무엇을: 봇짐(무작위) · 얼마에: %d엽전\n확률: %s\n기대값 %.2f엽전 (환급률 %.1f%%) · 오늘 남은 횟수 %d/%d · 쿨다운 %s\n어떻게: 보부상 앞에서 [엽전 떨어뜨리기] %d번(지금 %d/%d) 또는 좌하단 [보부상 봇짐] 버튼" % [
		cost, get_peddler_odds_text(), ev, (ev / float(maxi(1, cost))) * 100.0,
		rem, int(peddler.get("daily_limit", 3)), cd_txt, cost, paid, cost,
	]


func get_shipyard_guide_text() -> String:
	if shipyard.is_empty():
		return ""
	var stages: Array = shipyard.get("stages", [])
	var st := int(shipyard.get("stage", 0))
	if st >= stages.size():
		return "조선소 — %s 수리 완료! 월드맵(M)에서 출항하세요\n출항 조건: 이 섬의 귀문 2개 봉인 (%s)" % [str(shipyard.get("ship_name", "판옥선")), "완료" if is_region_cleared() else "미완료"]
	var stg: Dictionary = stages[st]
	var cost := int(stg.get("cost", 4))
	var paid := int(shipyard.get("coins", 0))
	return "조선소 — %s 수리 %d/%d단계: %s (%d/%d엽전)\n[엽전 떨어뜨리기]로 엽전을 투입하세요 · 수리 완료 + 귀문 봉인 시 월드맵에서 출항" % [
		str(shipyard.get("ship_name", "판옥선")), st + 1, stages.size(), str(stg.get("label", "수리")), paid, cost,
	]


func get_mount_site_guide_text(mount_id: String) -> String:
	var ms := _get_mount_site_runtime(mount_id)
	if ms.is_empty():
		return ""
	var label := str(ms["label"])
	var mlabel := _mount_label(mount_id)
	if _is_mount_unlocked(mount_id):
		return "%s — %s 탑승 가능! 탈것 마구간(본진 동쪽)이나 좌하단 버튼으로 교체" % [label, mlabel]
	if not _is_mount_discovered(mount_id):
		return ""
	if bool(ms.get("appearing", false)):
		return "%s — %s 등장 중! 이벤트가 끝나면 자동으로 탑승합니다" % [label, mlabel]
	var lock_txt := get_mount_site_lock_reason(mount_id)
	if lock_txt != "":
		return "%s — %s의 룬이 잠겨 있습니다 (%s)\n탈것 제단에서 옥을 바쳐 강림시킵니다" % [label, mlabel, lock_txt]
	return "%s — %s 해금: 옥 %d개 봉헌 (슬롯 %d/%d · 가진 옥 %d·금고 %d)\n좌하단 [봉헌] 버튼으로 옥 1개씩 채우세요 — 다 채우면 등장 이벤트" % [label, mlabel, int(ms.get("cost", 0)), int(ms.get("paid_jades", 0)), int(ms.get("cost", 0)), king_jades, vault_jades]


func _landmark_reward_text(reward: String) -> String:
	match reward:
		"ruins":
			return "보호 부적 1장 + 엽전 2"
		"stamina":
			return "탈것 최대 기력 +20"
		"beacon":
			return "매 새벽 봉화 세금 +1엽전"
		"lighthouse":
			return "뱃길 등대 점등 + 보호 부적 1장"
		"treasure":
			return "엽전 +3 + 보호 부적 1장"
	return "히든피스"


func get_landmark_guide_text(lm: Dictionary) -> String:
	if lm.get("opened", false):
		return "%s — 완료" % str(lm.get("label", "랜드마크"))
	return "%s — %d/%d엽전: [엽전 떨어뜨리기]로 투입하면 %s" % [str(lm.get("label", "")), int(lm.get("coins", 0)), int(lm.get("cost", 3)), _landmark_reward_text(str(lm.get("reward", "")))]


func get_hunting_guide_text(idx: int) -> String:
	if idx < 0 or idx >= hunting_grounds.size():
		return ""
	var hg: Dictionary = hunting_grounds[idx]
	var cap := get_hunting_ground_capacity(idx)
	var buildings := get_hunting_ground_building_count(idx)
	var tiers := get_hunting_ground_tower_tiers(idx)
	var eff := get_hunting_efficiency_mult(idx)
	var fb: Dictionary = balance.get_value("towers", "field_bonus", {})
	var camp_txt := "캠프 차단됨!" if is_camp_displaced(idx) else "방랑자 캠프 가동 중"
	return "%s 사냥터 — 토끼·사슴 수용 %d/%d마리 · 사냥 효율 x%.2f · %s\n들판 망루 합계 Lv.%d (효율 +%.0f%%/Lv · 활잡이 사거리 +%.0f/Lv) · 건물 %d개로 수용 -%d (논·화차·전초기지)" % [
		str(hg.get("name", "들판")), cap, int(hg.get("max_wildlife", 2)), eff, camp_txt, tiers,
		float(fb.get("hunt_bonus_per_tier", 0.25)) * 100.0, float(fb.get("archer_range_bonus_per_tier", 45.0)),
		buildings, buildings * int(hg.get("building_capacity_cost", 1)),
	]


func get_outpost_guide_text(op: Dictionary) -> String:
	if bool(op.get("built", false)):
		return "%s (건설됨) — 밤마다 전초 망루가 화살 사격(비행 격추) · 영토 확장으로 위협 +%.0f%%" % [str(op["label"]), float(balance.get_value("wave_scaling", "expansion", {}).get("outpost", 0.06)) * 100.0]
	if bool(op.get("site_ready", false)):
		var pr := clampf(float(op.get("build_work", 0.0)) / maxf(0.1, float(balance.get_value("builder_work", "outpost_build_sec", 5.0))), 0.0, 1.0)
		return "%s — 자재 준비 완료, 공사 %d%% · 목수가 %.0f초 작업해야 완공 (목수 부족 시 지연)" % [str(op["label"]), int(pr * 100.0), float(balance.get_value("builder_work", "outpost_build_sec", 5.0))]
	return "%s — %d/%d엽전: [엽전 떨어뜨리기]로 건설 (본진 %d단계)\n건설하면 밤마다 전초 망루가 쏘지만 — 이 들판 사냥터 수용 -1 · 캠프가 덮이면 모집 중단 · 영토 확장으로 위협 +%.0f%%" % [
		str(op["label"]), int(op.get("coins", 0)), int(op.get("cost", 6)), int(op.get("required_town_tier", 2)),
		float(balance.get_value("wave_scaling", "expansion", {}).get("outpost", 0.06)) * 100.0,
	]


func get_jade_chest_guide_text(ch: Dictionary) -> String:
	if bool(ch.get("opened", false)):
		return "%s (개방됨) — 옥은 다시 나오지 않습니다" % str(ch["label"])
	return "%s — [엽전 떨어뜨리기] %d닢으로 열면 옥 %d개 (유한 획득 · 개방 시 자동 저장)" % [str(ch["label"]), int(ch.get("cost", 2)), int(ch.get("jades", 3))]


func get_quarry_guide_text() -> String:
	if quarry.is_empty():
		return ""
	if bool(quarry.get("opened", false)):
		return "채석장 (개방됨) — 석재 기술 해금: 석벽 Lv.2·Lv.3 · 석탑 망루 Lv.2 (석재는 비축하지 않는 기술 티어)"
	return "채석장 — %d/%d엽전: [엽전 떨어뜨리기]로 열면 석재 기술 해금 (석벽·석탑 티어 · 석재 비축 없음)" % [int(quarry.get("coins", 0)), int(quarry.get("cost", 10))]


func get_hermit_guide_text() -> String:
	if hermit.is_empty():
		return ""
	if hermit_unlocked:
		return "은둔자 장수 — 장군이 각성했습니다 (공격력 x%.1f · 사거리 +%.0f)" % [float(hermit.get("general_damage_mult", 1.6)), float(hermit.get("general_range_bonus", 80.0))]
	return "은둔자 장수 — 옥 %d개를 바치면 장군 각성 (공격력 x%.1f · 사거리 +%.0f)\n좌하단 [청하기] 버튼 · 소지 옥 %d · 금고 %d" % [int(hermit.get("cost", 3)), float(hermit.get("general_damage_mult", 1.6)), float(hermit.get("general_range_bonus", 80.0)), king_jades, vault_jades]


func get_statue_guide_text(st: Dictionary) -> String:
	if bool(st.get("opened", false)):
		return "%s — 봉헌 완료: %s" % [str(st["label"]), str(st.get("desc", ""))]
	return "%s — 옥 %d개 봉헌으로 %s\n좌하단 [봉헌] 버튼 · 소지 옥 %d · 금고 %d" % [str(st["label"]), int(st.get("cost", 2)), str(st.get("desc", "")), king_jades, vault_jades]


func get_companion_guide_text() -> String:
	if companion_site.is_empty():
		return ""
	if has_sapsal:
		return "삽살개 동반자 — 밤이 오기 전 위협의 방향·규모·변종을 미리 짖어 알려줍니다\n" + get_sapsal_warning()
	if not companion_discovered:
		return "%s — 가까이 다가가면 삽살개가 발견됩니다" % str(companion_site["label"])
	return "%s — 삽살개 동반자: 엽전 %d/%d닢 ([엽전 떨어뜨리기]로 봉사) → 밤 웨이브 방향·규모 예고" % [str(companion_site["label"]), int(companion_site.get("coins", 0)), int(companion_site["cost"])]


func get_field_tower_guide_text(t: Dictionary) -> String:
	var fb: Dictionary = balance.get_value("towers", "field_bonus", {})
	var base := "들판 망루 — 사냥터 효율 +%.0f%%/Lv · 활잡이 사거리 +%.0f/Lv · Lv.2 지붕은 날도깨비 격추" % [float(fb.get("hunt_bonus_per_tier", 0.25)) * 100.0, float(fb.get("archer_range_bonus_per_tier", 45.0))]
	if not is_sector_unlocked_at(float(t["x"])):
		return base + "\n%s" % get_sector_name_at(float(t["x"]))
	return base


func get_nearby_guide_text() -> String:
	if is_game_over or not game_started:
		return ""
	if is_near_peddler():
		return get_peddler_guide_text()
	if not peddler.is_empty() and not get_peddler_active() and absf(king_x - float(peddler["x"])) <= 90.0:
		return "빈 자리 — 보부상이 숲이 사라진 뒤 짐을 싸서 떠났습니다"
	# Sprint 17: 작은 귀문 · 확장 맵 탐험 이벤트 근접 안내
	for sg in small_gates:
		if absf(king_x - float(sg["x"])) <= 120.0:
			return get_small_gate_guide_text(sg)
	for ev in exploration_events:
		if absf(king_x - float(ev["x"])) <= 85.0:
			if bool(ev.get("completed", false)):
				continue
			return get_exploration_event_guide_text(ev)
	# Sprint 24: 섬 고유 보장 옥 획득처·고유 이벤트 근접 안내
	if not island_jade_site.is_empty() and absf(king_x - float(island_jade_site["x"])) <= 96.0:
		return get_island_jade_guide_text()
	for iev_g in island_events:
		if absf(king_x - float(iev_g["x"])) <= 85.0:
			if bool(iev_g.get("completed", false)):
				continue
			return get_island_event_guide_text(iev_g)
	var fgi := get_forest_at(king_x, 0.0)
	if fgi != -1:
		return get_forest_guide_text(fgi)
	for fi in range(forests.size()):
		if absf(king_x - float(forests[fi].get("sign_x", forests[fi]["x"]))) <= 70.0:
			return get_forest_guide_text(fi)
	# Sprint 16: 분산 나무 안내(감속 범위 안) — 벌목 전에는 자연 방벽, 베이면 그루터기
	var nti := get_tree_at(king_x, 0.0, true)
	if nti != -1:
		return get_tree_guide_text(trees[nti])
	for si2 in range(stamina_spots.size()):
		var spd := stamina_spots[si2]
		if absf(king_x - float(spd["x"])) <= float(spd.get("radius", 90.0)):
			return "%s — 탈것 기력이 빠르게 회복됩니다 (+%.0f/초)\n%s" % [str(spd["label"]), float(balance.get_value("stamina", "spot_regen_per_sec", 30.0)), get_stamina_guide_text()]
	for jc in jade_chests:
		if absf(king_x - float(jc["x"])) <= 96.0:
			return get_jade_chest_guide_text(jc)
	if not quarry.is_empty() and absf(king_x - float(quarry["x"])) <= 110.0:
		return get_quarry_guide_text()
	if not hermit.is_empty() and absf(king_x - float(hermit["x"])) <= 110.0:
		return get_hermit_guide_text()
	for stq in stone_statues:
		if absf(king_x - float(stq["x"])) <= 100.0:
			return get_statue_guide_text(stq)
	if not shipyard.is_empty() and absf(king_x - float(shipyard["x"])) <= 110.0:
		return get_shipyard_guide_text()
	var ms := _get_near_mount_site(110.0)
	if not ms.is_empty():
		return get_mount_site_guide_text(str(ms["id"]))
	if not general_joined:
		var gj_txt := get_general_join_guide_text()
		if gj_txt != "" and absf(king_x - general_join_x) <= 260.0:
			return gj_txt
	for hp in hidden_pieces:
		if not bool(hp.get("discovered", false)) and absf(king_x - float(hp["x"])) <= float(hp.get("discover_radius", 95.0)) + 80.0:
			return "히든피스 기운 — %s (%s). 가까이 가면 발견되어 %s가 발동합니다" % [str(hp.get("hint", "")), str(hp.get("label", "")), str(hp.get("effect", ""))]
		if bool(hp.get("discovered", false)) and absf(king_x - float(hp["x"])) <= 120.0:
			return "%s (히든피스 발견) — %s" % [str(hp.get("label", "")), str(hp.get("effect", ""))]
	if not region_landmark.is_empty() and absf(king_x - float(region_landmark.get("x", 0.0))) <= 150.0:
		return "랜드마크 · %s — %s" % [str(region_landmark.get("label", "")), str(region_landmark.get("desc", ""))]
	for lm in landmarks:
		if absf(king_x - float(lm["x"])) <= 96.0:
			return get_landmark_guide_text(lm)
	if _get_near_signpost() != -1:
		return "이정표 — 좌하단 [이정표: 본진으로 귀환] 버튼으로 본진에 빠르게 돌아갑니다 (쿨다운 %.0f초)" % maxf(0.0, signpost_cooldown)
	if not dice_board.is_empty() and absf(king_x - float(dice_board["x"])) <= 90.0:
		return "저잣거리 주사위 — %d엽전 · 1일 %d회 · 쿨다운 %.0f초 · 좌하단 [상황 버튼] 탭" % [int(dice_board.get("cost", 2)), int(dice_board.get("daily_limit", 5)), float(dice_board.get("cooldown_sec", 8.0))]
	if not hidden_tree.is_empty() and absf(king_x - float(hidden_tree.get("x", -900.0))) <= 80.0 and not hidden_tree.get("opened", false):
		return "고목(히든피스) — %d엽전: [엽전 떨어뜨리기]로 투입하면 보호 부적 1장" % int(hidden_tree["cost"])
	if not hidden_shrine.is_empty() and absf(king_x - float(hidden_shrine.get("x", 1110.0))) <= 80.0 and not hidden_shrine.get("opened", false):
		return "오래된 성황당 — %d엽전: 활잡이 공격 +10%·목수 성벽 수리 +25%·공속 영구 향상, 15초 사기" % int(hidden_shrine["cost"])
	for op in outposts:
		if absf(king_x - float(op["x"])) <= 90.0:
			return get_outpost_guide_text(op)
	if not companion_site.is_empty() and absf(king_x - float(companion_site["x"])) <= 110.0:
		return get_companion_guide_text()
	for tw in towers:
		if bool(tw.get("field", false)) and absf(king_x - float(tw["x"])) <= 70.0:
			return get_field_tower_guide_text(tw)
	var hgi := get_hunting_ground_index_at(king_x, 0.0)
	if hgi != -1:
		return get_hunting_guide_text(hgi)
	for ci in range(camps.size()):
		if absf(king_x - float(camps[ci]["x"])) <= 70.0:
			if is_camp_displaced(ci):
				return "방랑자 캠프 자리 — 건물이 들어서 모집이 중단되었습니다"
			var vrc: Dictionary = balance.data.get("vagrant_respawn", {}) if balance.data.get("vagrant_respawn", {}) is Dictionary else {}
			return "방랑자 캠프 — %.0f초마다 방랑자 1명 합류(전체 최대 %d명 · 캠프마다 %d명) · 이 자리에 건물을 세우면 그 캠프는 모집 중단" % [float(vrc.get("interval_sec", 10.0)), int(vrc.get("cap_total", 8)), int(vrc.get("cap_per_camp", 4))]
	if absf(king_x - mount_stable_x) <= 90.0:
		var names: Array = []
		for mid in _get_unlocked_mount_ids():
			names.append(_mount_label(str(mid)))
		return "탈것 마구간 — 보유: %s · 탈것은 섬마다 하나씩(유배도 조랑말 → 더 큰 섬 황소 → 강화도 노루 → 한양 호랑이·해태) 발견·해금합니다" % ", ".join(PackedStringArray(names))
	return ""


# =========================================================
# Sprint 29 (29): 플레이 모드 적시 알림 — 우선순위·동시 표시 수·유지 시간·쿨다운 규칙
# =========================================================
func _play_notify_cfg() -> Dictionary:
	var v: Variant = balance.data.get("play_notify", {})
	return v if v is Dictionary else {}


func _play_notify_duration(priority: int) -> float:
	var d: Variant = _play_notify_cfg().get("duration_by_priority", {})
	if not (d is Dictionary):
		d = {}
	if priority >= 90:
		return float((d as Dictionary).get("critical", 3.5))
	if priority >= 75:
		return float((d as Dictionary).get("urgent", 3.0))
	if priority >= 55:
		return float((d as Dictionary).get("objective", 3.0))
	return float((d as Dictionary).get("hint", 2.5))


func _any_sailable_region() -> bool:
	for i in range(get_region_count()):
		if i != region_idx and can_sail_to(i):
			return true
	return false


func _get_play_notify_candidates() -> Array:
	# 반환: [{key, text, priority, cooldown_sec}] — 위험(95) > 출항/해질녘(85~90) > 다음 목표(60~75) > 짧은 힌트(40~55)
	var out: Array = []
	if is_game_over or not game_started or intro_active:
		return out
	# ① critical: 쓰러진 무관 (회복 방법)
	var downed_d := INF
	for ui in range(units.size()):
		var u: Dictionary = units[ui]
		if int(u["job"]) != Job.OFFICER or not bool(u.get("downed", false)):
			continue
		downed_d = minf(downed_d, absf(float(u["x"]) - king_x))
	if downed_d < INF and downed_d > float(balance.get_value("officer", "revive_radius", 60.0)):
		out.append({"key": "downed_officer", "priority": 95, "cooldown_sec": 8.0, "text": "쓰러진 무관 — 곁에서 [엽전 떨어뜨리기]로 엽전 %d닢을 주면 일어납니다" % get_officer_revive_cost()})
	# ② critical: 성벽 붕괴
	for w in walls:
		if bool(w.get("outer", false)):
			continue
		if bool(w.get("collapsed", false)):
			out.append({"key": "wall_collapsed", "priority": 92, "cooldown_sec": 30.0, "text": "성벽 붕괴! 목수가 급히 복구합니다 — 무관을 앞세워 막으세요"})
	# ③ 출항 가능
	if _any_sailable_region():
		out.append({"key": "sail_ready", "priority": 88, "cooldown_sec": 45.0, "text": "출항 준비 완료 — 월드맵에서 다음 섬으로 출항하세요!"})
	# ④ 궁장 합류 (2섬): 진행 중 또는 접근/안내
	var reg := _get_region()
	var gj: Dictionary = reg.get("general_join", {}) if reg.get("general_join", {}) is Dictionary else {}
	if not gj.is_empty() and not general_joined:
		var gj_dist := absf(king_x - general_join_x)
		if general_join_event_active:
			out.append({"key": "general_join_fight", "priority": 86, "cooldown_sec": 12.0, "text": "장군을 돕는 도깨비 %d마리를 물리치면 합류합니다" % general_join_enemies})
		elif gj_dist <= 900.0:
			out.append({"key": "general_join_near", "priority": 86, "cooldown_sec": 25.0, "text": "장군이 도깨비와 맞서고 있습니다 — 가까이 가서 돕고 합류시키세요"})
		elif region_idx == 1 and day == 1 and phase == Phase.DAY:
			out.append({"key": "general_join_guide", "priority": 58, "cooldown_sec": 60.0, "text": "동쪽 성황당 옆에 장군이 도깨비와 맞서고 있습니다 — 동쪽으로 가서 만나세요"})
	# ⑤ 해질녘 귀환
	if phase == Phase.DUSK_WARNING and (not is_in_territory(king_x) or absf(king_x) > 1200.0):
		out.append({"key": "dusk_return", "priority": 85, "cooldown_sec": 15.0, "text": "해질녘 — 밤이 오기 전에 본진이나 이정표로 돌아가세요"})
	# ⑥ 밤 방어 첫 안내
	if phase == Phase.NIGHT and day <= 2 and wave_spawn_queue > 0:
		out.append({"key": "night_defend", "priority": 64, "cooldown_sec": 40.0, "text": "밤 — 도깨비가 성벽으로 옵니다. 활잡이는 성벽 안쪽에서 쏩니다"})
	# ⑦ 근처 상호작용 힌트 (짧은 목표)
	if phase == Phase.DAY or phase == Phase.DUSK_WARNING:
		for sh in shops:
			if str(sh.get("id", "")) == "shop_bow" and absf(float(sh["x"]) - king_x) <= 120.0:
				out.append({"key": "bow_shop_hint", "priority": 60, "cooldown_sec": 40.0, "text": "활 상점 — 백성 모집(1닢) 뒤 활 2닢을 내면 활잡이가 됩니다"})
		if not quarry.is_empty() and not bool(quarry.get("opened", false)) and absf(float(quarry["x"]) - king_x) <= 150.0:
			out.append({"key": "quarry_hint", "priority": 60, "cooldown_sec": 40.0, "text": "채석장 — 엽전 10닢을 내면 석벽·석탑 기술이 열립니다"})
		for w in walls:
			if not bool(w.get("outer", false)) and int(w["tier"]) == 0 and not bool(w.get("constructing", false)) and absf(float(w["x"]) - king_x) <= 110.0:
				out.append({"key": "wall_hint", "priority": 55, "cooldown_sec": 40.0, "text": "성벽 터 — 엽전 2닢을 내면 목수가 목책을 짓습니다"})
				break
		for sg in small_gates:
			if not bool(sg.get("destroyed", false)) and absf(float(sg["x"]) - king_x) <= 220.0:
				if count_units(Job.OFFICER) > 0:
					out.append({"key": "small_gate_hint", "priority": 62, "cooldown_sec": 35.0, "text": "작은 귀문 — [상황 버튼]으로 무관을 보내면 낮에 봉쇄할 수 있습니다"})
				else:
					out.append({"key": "small_gate_need_officer", "priority": 62, "cooldown_sec": 45.0, "text": "작은 귀문 — 무관이 있어야 봉쇄할 수 있습니다 ([무관 승진] 4엽전)"})
				break
	# ⑧ 첫 목표 (인트로 직후)
	if intro_completed and day == 1 and phase == Phase.DAY and tutorial_step == 0:
		out.append({"key": "goal_day1", "priority": 56, "cooldown_sec": 90.0, "text": "목표 — 성벽을 쌓고 백성을 모아 첫 밤을 지키세요"})
	# ⑨ 탈것 서식지 단서 (Sprint 30 · 34번)
	_append_mount_habitat_hints(out)
	return out


func _append_mount_habitat_hints(out: Array) -> void:
	# Sprint 30 (34번): 탈것 서식지 적시 힌트 — 가까우면 소리·랜드마크, 중간이면 돌탑, 멀면 방향과 거리
	for ms in _mount_sites_runtime:
		var mid := str(ms["id"])
		if _is_mount_discovered(mid):
			continue
		var mx := float(ms.get("x", 0.0))
		var dist := absf(mx - king_x)
		var dir_txt := "동쪽 →" if mx > king_x else "← 서쪽"
		var wl := str(ms.get("waystone_label", _mount_label(mid)))
		if dist <= 1200.0:
			var near_txt := str(ms.get("hint_near", ""))
			if near_txt == "":
				near_txt = "%s이 가깝습니다" % wl
			out.append({"key": "mount_habitat_near_%s" % mid, "priority": 63, "cooldown_sec": 30.0, "text": "%s (%s %dpx)" % [near_txt, dir_txt, int(dist)]})
		elif dist <= 9000.0:
			var mid_txt := str(ms.get("hint_mid", ""))
			if mid_txt == "":
				mid_txt = "%s 근처" % wl
			out.append({"key": "mount_habitat_mid_%s" % mid, "priority": 50, "cooldown_sec": 70.0, "text": "%s (%s %dpx)" % [mid_txt, dir_txt, int(dist)]})
		else:
			var far_txt := str(ms.get("hint_far", ""))
			if far_txt == "":
				far_txt = "%s이 %s 먼 곳에 있습니다" % [_mount_label(mid), dir_txt]
			out.append({"key": "mount_habitat_far_%s" % mid, "priority": 46, "cooldown_sec": 150.0, "text": "%s (%dpx)" % [far_txt, int(dist)]})


func _update_play_notify(delta: float) -> void:
	play_notify_clock += delta
	if not play_notify_current.is_empty():
		play_notify_current["timer"] = maxf(0.0, float(play_notify_current.get("timer", 0.0)) - delta)
		if float(play_notify_current["timer"]) <= 0.0:
			play_notify_current = {}
	var cands := _get_play_notify_candidates()
	if cands.is_empty():
		return
	cands.sort_custom(func(a, b): return int(a.get("priority", 0)) > int(b.get("priority", 0)))
	# 최대 동시 표시 수 = max_simultaneous(기본 1): 표시 중인 알림보다 높은 우선순위만 선점한다
	var max_sim := maxi(1, int(_play_notify_cfg().get("max_simultaneous", 1)))
	if play_notify_current.is_empty() == false and max_sim <= 1:
		if int(play_notify_current.get("priority", -1)) >= int((cands[0] as Dictionary).get("priority", 0)):
			return
	var cur_key := str(play_notify_current.get("key", ""))
	for c in cands:
		var key := str(c.get("key", ""))
		if key == cur_key:
			return
		var cd := float(c.get("cooldown_sec", _play_notify_cfg().get("default_cooldown_sec", 25.0)))
		if play_notify_clock - float(play_notify_last.get(key, -99999.0)) < cd:
			continue
		var prio := int(c.get("priority", 0))
		play_notify_current = {"key": key, "text": str(c.get("text", "")), "priority": prio, "timer": _play_notify_duration(prio)}
		play_notify_last[key] = play_notify_clock
		play_notify_shown_total += 1
		return


func get_play_notify_text() -> String:
	if play_notify_current.is_empty() or float(play_notify_current.get("timer", 0.0)) <= 0.0:
		return ""
	return str(play_notify_current.get("text", ""))


# ---------------- Sprint 13: 디버그 단축 (F9) ----------------
func toggle_debug_mode() -> bool:
	debug_mode = not debug_mode
	add_banner(("개발자 모드 ON — 좌표·웨이브·디버그 키 표시 (N 밤/낮 · R 비 · C 엽전 · W 엽전 드롭 · E 성벽 · B 전투 · F2 탈것 · F3 보장옥 · F4 섬이벤트 · F5 성벽티어 · F6 인트로 · F7 주머니 · F8 활 상점 · [ 목수 분산 · ] 목수 협동)" if debug_mode else "유저 모드로 전환했습니다"), 2.5)
	if btn_dev != null:
		btn_dev.text = "개발자 모드: 켬 (F1)" if debug_mode else "개발자 모드: 끔 (F1)"
	if debug_label != null:
		debug_label.visible = debug_mode
	_update_hud()
	return debug_mode


func _handle_debug_key(keycode: int) -> bool:
	var action := ""
	match keycode:
		KEY_N: action = "night" if phase != Phase.NIGHT else "day"
		KEY_R: action = "rain" if (weather_today != "rain" or weather_forced == "clear") else "clear_rain"
		KEY_C: action = "coins"
		KEY_1: action = "shipyard"
		KEY_2: action = "haetae"
		KEY_3: action = "cheongryong"
		KEY_4: action = "peddler"
		KEY_5: action = "shrine"
		KEY_6: action = "signpost"
		KEY_7: action = "beacon"
		KEY_8: action = "sapsal"
		KEY_9: action = "outpost"
		KEY_0: action = "town"
		KEY_Q: action = "quarry"
		KEY_H: action = "hermit"
		KEY_J: action = "jade"
		KEY_G: action = "small_gate"
		KEY_T: action = "explore_event"
		KEY_W: action = "coin_drop"
		KEY_E: action = "wall"
		KEY_B: action = "battle"
		KEY_Z: action = "jades"
		KEY_X: action = "break_gate"
		KEY_V: action = "tier_up"
		KEY_Y: action = "territory"
		KEY_K: action = "seal_drop"
		KEY_L: action = "seal_take"
		KEY_O: action = "join_site"
		KEY_PAGEUP: action = "join_clear"
		KEY_P: action = "hidden_piece"
		KEY_I: action = "mount_site"
		KEY_U: action = "next_region"
		KEY_F2: action = "next_mount"
		KEY_F3: action = "island_jade"
		KEY_F4: action = "island_event"
		KEY_F5: action = "wall_tier"
		KEY_F6: action = "replay_intro"
		KEY_F7: action = "pouch_demo"
		KEY_F8: action = "shop_bow"
		KEY_BRACKETLEFT: action = "builder_spread_demo"
		KEY_BRACKETRIGHT: action = "builder_coop_demo"
		KEY_MINUS: action = "archer_balance_demo"
		KEY_EQUAL: action = "officer_wall_demo"
		KEY_COMMA: action = "officer_block_demo"
		KEY_PERIOD: action = "gate_squad_demo"
		KEY_SEMICOLON: action = "archer_hold_demo"
		KEY_APOSTROPHE: action = "officer_split_demo"
		KEY_F10: action = "officer_down_demo"
		KEY_SLASH: action = "view_east_wall"
		KEY_BACKSLASH: action = "view_west_wall"
		KEY_HOME: action = "lineup_demo"
	if action == "":
		return false
	return apply_debug_action(action)


func apply_debug_action(action: String) -> bool:
	if not debug_mode:
		return false
	if action != "lineup_demo":
		debug_lineup_freeze = false
	match action:
		"night":
			if phase != Phase.NIGHT:
				_enter_night()
				wave_spawn_queue = 0
				dokkaebis.clear()
			add_banner("디버그: 밤", 1.5)
			return true
		"day":
			if phase == Phase.NIGHT:
				_enter_dawn_summary()
				_enter_day()
			dokkaebis.clear()
			phase = Phase.DAY
			phase_timer = day_duration
			dusk_triggered_today = false
			wave_spawn_queue = 0
			add_banner("디버그: 낮", 1.5)
			return true
		"rain":
			force_weather("rain")
			add_banner("디버그: 비", 1.5)
			return true
		"clear_rain":
			force_weather("clear")
			add_banner("디버그: 맑음", 1.5)
			return true
		"coins":
			king_coins = mini(king_max_coins, king_coins + 10)
			return true
		"shipyard":
			king_x = float(shipyard.get("x", 1350.0))
			return true
		"peddler":
			king_x = float(peddler.get("x", 520.0))
			return true
		"dice":
			king_x = float(dice_board.get("x", 680.0))
			return true
		"shrine":
			king_x = float(hidden_shrine.get("x", 920.0))
			return true
		"haetae":
			king_x = float(_get_mount_site_runtime("haetae").get("x", 19055.0))
			return true
		"cheongryong":
			king_x = float(_get_mount_site_runtime("cheongryong").get("x", 29835.0))
			return true
		"beacon":
			king_x = float(_get_landmark("beacon").get("x", 2400.0))
			return true
		"signpost":
			king_x = float(signposts[1]["x"]) if signposts.size() > 1 else 0.0
			return true
		"sapsal":
			if not companion_site.is_empty():
				king_x = float(companion_site["x"])
			return true
		"outpost":
			if not outposts.is_empty():
				king_x = float(outposts[0]["x"])
			return true
		"town":
			king_x = 0.0
			return true
		"quarry":
			if not quarry.is_empty():
				king_x = float(quarry["x"])
			return true
		"hermit":
			if not hermit.is_empty():
				king_x = float(hermit["x"])
			return true
		"jade":
			for jc in jade_chests:
				if not bool(jc.get("opened", false)):
					king_x = float(jc["x"])
					break
			return true
		"small_gate":
			if not small_gates.is_empty():
				king_x = float(small_gates[0]["x"]) + 110.0
			return true
		"explore_event":
			for ev_d in exploration_events:
				if not bool(ev_d.get("completed", false)) and str(ev_d.get("kind", "")) != "ambush":
					king_x = float(ev_d["x"])
					break
			return true
		"statue":
			if not stone_statues.is_empty():
				king_x = float(stone_statues[0]["x"])
			return true
		"coin_drop":
			_spawn_coin_burst(5, king_x + 40.0, 70.0, "burst")
			add_banner("디버그: 엽전 5닢 드롭", 1.5)
			return true
		"jades":
			grant_jades(5)
			add_banner("디버그: 옥 5개 (소지 %d · 금고 %d)" % [king_jades, vault_jades], 1.5)
			return true
		"break_gate":
			var broken := 0
			for gi_d in range(small_gates.size()):
				if not bool(small_gates[gi_d].get("destroyed", false)):
					if damage_small_gate(gi_d, 9999.0):
						broken += 1
			add_banner("디버그: 작은 귀문 %d곳 봉쇄 (누적 %d곳)" % [broken, get_small_gates_destroyed_count()], 1.5)
			return true
		"tier_up":
			town_center["tier"] = mini(int(town_center.get("max_tier", 3)), int(town_center.get("tier", 1)) + 1)
			add_banner("디버그: 본진 %d단계" % int(town_center["tier"]), 1.5)
			return true
		"territory":
			# Sprint 21: 영토 확장 데모 — 양쪽 큰 귀문 봉인 + 오른쪽 외성 1단계(wall_R2) 건설 + 경계 부근으로 이동
			for pp in portals:
				pp["destroyed"] = true
			var hp_arr_t: Array = balance.get_value("walls", "hp_by_tier", [0, 30, 70, 140])
			for w in walls:
				if bool(w.get("outer", false)) and int(w.get("side", 1)) == 1 and int(w.get("stage", 1)) == 1:
					w["tier"] = 1
					w["max_hp"] = float(hp_arr_t[1])
					w["hp"] = float(hp_arr_t[1])
					king_x = float(w["x"]) - 420.0
					break
			var tb_d := get_territory_bounds()
			add_banner("디버그: 영토 확장 데모 — 오른쪽 외성 1단계 건설 · 영토 %d ~ %d" % [int(tb_d.x), int(tb_d.y)], 2.5)
			return true
		"wall":
			if not walls.is_empty():
				king_x = float(walls[0]["x"])
			return true
		"seal_drop":
			# Sprint 22 라이브 확인: 어보 낙하 경고 연출 테스트
			king_coins = 0
			has_royal_seal = true
			royal_seal_dropped = false
			has_protection_talisman = false
			is_game_over = false
			dokkaebis.clear()
			damage_king("normal")
			add_banner("디버그: 어보 낙하 테스트", 1.5)
			return true
		"seal_take":
			# Sprint 22 라이브 확인: 어보 낙하 + 어보도둑이 채 가 귀문으로 도주 (추격 HUD·게임오버 테스트)
			if not royal_seal_dropped:
				king_coins = 0
				has_royal_seal = true
				royal_seal_dropped = false
				has_protection_talisman = false
				is_game_over = false
				dokkaebis.clear()
				damage_king("normal")
			var sx_dbg := clampf(royal_seal_x, world_min_x + 80.0, world_max_x - 80.0)
			var sside_dbg := -1 if sx_dbg < 0.0 else 1
			_spawn_dokkaebi(sside_dbg, "thief")
			if not dokkaebis.is_empty():
				var de_dbg: Dictionary = dokkaebis[dokkaebis.size() - 1]
				de_dbg["x"] = sx_dbg
				# 라이브 확인용: 먼 큰 귀문(±6,952/7,084)으로 도주시켜 추격 HUD를 오래 보여준다
				de_dbg["from_gate"] = "big"
				_dokkaebi_grab_seal(de_dbg)
			return true
		"join_clear":
			# Sprint 29 라이브 확인: 궁장 합류 이벤트 중인 수호 도깨비를 모두 처치해 합류 완료를 확인
			var jc_cnt := 0
			for ji_d in range(dokkaebis.size() - 1, -1, -1):
				if bool(dokkaebis[ji_d].get("join_guard", false)):
					_apply_dokkaebi_damage(ji_d, 999.0, "unit", -1)
					jc_cnt += 1
			return jc_cnt > 0
		"join_site":
			# Sprint 23 라이브 확인: 궁장 합류 지점으로 이동
			var gj_d: Dictionary = _get_region().get("general_join", {}) if _get_region().get("general_join", {}) is Dictionary else {}
			if not gj_d.is_empty() and not general_joined:
				king_x = general_join_x
				return true
			return false
		"hidden_piece":
			# Sprint 23 라이브 확인: 가장 가까운 미발견 히든피스로 이동
			var best_hp_d := {}
			var best_hp_dist := INF
			for hp_d in hidden_pieces:
				if bool(hp_d.get("discovered", false)):
					continue
				var dd := absf(float(hp_d["x"]) - king_x)
				if dd < best_hp_dist:
					best_hp_dist = dd
					best_hp_d = hp_d
			if not best_hp_d.is_empty():
				king_x = float(best_hp_d["x"])
				return true
			return false
		"mount_site":
			# Sprint 23 라이브 확인: 이 섬의 탈것 지대로 이동
			if not _mount_sites_runtime.is_empty():
				king_x = float(_mount_sites_runtime[0]["x"])
				return true
			return false
		"next_region":
			# Sprint 23 라이브 확인: 다음 섬으로 출항 (디버그 전용)
			if region_idx >= 3:
				return false
			var nxt := region_idx + 1
			if not cleared_regions.has(region_idx):
				cleared_regions.append(region_idx)
			if shipyard.has("stages") and shipyard.has("stage"):
				shipyard["stage"] = (shipyard["stages"] as Array).size()
			shipyard["coins"] = 0
			if nxt >= 3:
				hangang_route_passed = true
			sail_to_region(nxt)
			return true
		"next_mount":
			# Sprint 24 라이브 확인: 탈것 5종을 차례로 해금·탑승 (밤 횃불 위치 확인)
			var m_order: Array = balance.data.get("mounts", {}).get("order", ["horse", "bull", "noru", "tiger", "haetae"])
			var cur_i := m_order.find(current_mount)
			var nm_id := str(m_order[(cur_i + 1) % m_order.size()])
			for mid_u in ["horse", "bull", "noru", "tiger", "haetae"]:
				if mid_u == nm_id or nm_id == "horse":
					_set_mount_discovered(mid_u, true)
					_set_mount_unlocked(mid_u, true)
			_apply_mount_stats(nm_id)
			current_mount = nm_id
			add_banner("디버그: 탈것 → %s" % _mount_label(nm_id), 1.5)
			return true
		"island_jade":
			if not island_jade_site.is_empty():
				king_x = float(island_jade_site["x"])
				return true
			return false
		"island_event":
			for iev_dbg in island_events:
				if not bool(iev_dbg.get("completed", false)):
					king_x = float(iev_dbg["x"])
					return true
			return false
		"wall_tier":
			# Sprint 24 라이브 확인: 안쪽 성벽 2곳을 한 단계씩 올려 배경 성벽(나무→석재→대석성)을 보여준다
			var hp_arr_w: Array = balance.get_value("walls", "hp_by_tier", [0, 30, 70, 140])
			var any_up := false
			for wd in walls:
				if bool(wd.get("outer", false)):
					continue
				if int(wd.get("tier", 0)) < 3:
					wd["tier"] = int(wd.get("tier", 0)) + 1
					var hpm: float = float(hp_arr_w[clampi(int(wd["tier"]), 0, hp_arr_w.size() - 1)])
					wd["max_hp"] = hpm
					wd["hp"] = hpm
					any_up = true
			if any_up:
				king_x = 0.0
				add_banner("디버그: 성벽 → %s" % get_territory_wall_summary_text(), 2.0)
			return any_up
		"replay_intro":
			# Sprint 24 라이브 확인: 새 게임 인트로 다시 재생
			if is_headless_test:
				return false
			_init_world(0)
			game_started = true
			_ensure_small_gate_guards()
			begin_intro()
			return true
		"pouch_demo":
			# Sprint 24 라이브 확인: 주머니 UI 등장 + 동전 입출 애니메이션
			if get_pouch_free() > 0:
				add_yeopjeon(mini(3, get_pouch_free()))
			else:
				pouch_ui_trigger("gain", 3)
			add_banner("디버그: 엽전 주머니 표시", 1.5)
			return true
		"shop_bow":
			# Sprint 25 라이브 확인: 유배도 활 상점 위치로 이동
			for sh_dbg in shops:
				if str(sh_dbg.get("id", "")) == "shop_bow":
					king_x = float(sh_dbg["x"])
					return true
			return false
		"builder_spread_demo":
			# Sprint 25 라이브 확인: 인접한 두 현장(성벽 Lv.3 7초 · 망루 Lv.2 6초)에 목수 2명이 흩어져 1명씩 짓는다
			var hp_arr_bs: Array = balance.get_value("walls", "hp_by_tier", [0, 30, 70, 140])
			var wd_bs: Dictionary = walls[0]
			wd_bs["tier"] = 2
			wd_bs["max_hp"] = float(hp_arr_bs[2])
			wd_bs["hp"] = float(hp_arr_bs[2])
			_begin_construction(wd_bs, "wall_tier_3", 3)
			for twd in towers:
				if str(twd.get("id", "")) == "tower_L":
					twd["tier"] = 1
					_begin_construction(twd, "tower_tier_2", 2)
					break
			for ui_bs in range(units.size() - 1, -1, -1):
				if int(units[ui_bs]["job"]) == Job.BUILDER:
					units.remove_at(ui_bs)
			_spawn_unit(Job.BUILDER, -885.0)
			_spawn_unit(Job.BUILDER, -885.0)
			king_x = -885.0
			add_banner("디버그: 목수 분산 데모 — 목수 2명이 성벽 Lv.3·망루 Lv.2에 1명씩", 2.5)
			return true
		"builder_coop_demo":
			# Sprint 25 라이브 확인: 한 현장(본진 3단계 16초)에 목수 4명이 협동(x2.5 → 6.4초)
			town_center["tier"] = 2
			_begin_construction(town_center, "town_tier_3", 3)
			for ui_bc in range(units.size() - 1, -1, -1):
				if int(units[ui_bc]["job"]) == Job.BUILDER:
					units.remove_at(ui_bc)
			for bi_bc in range(4):
				_spawn_unit(Job.BUILDER, 0.0)
			king_x = 0.0
			add_banner("디버그: 목수 협동 데모 — 본진 3단계 공사에 목수 4명 (x2.5 → 6.4초)", 2.5)
			return true
		"archer_balance_demo":
			# Sprint 26 라이브 확인 (17번): 궁수 4명 → 서 2·동 2 균등 배치. 밤 방어선(서 -942/-916 · 동 942/916)에 선다
			if phase != Phase.NIGHT:
				_enter_night()
			tonight_wave_plan.clear()
			wave_spawn_queue = 0
			wave_spawn_index = 0
			dokkaebis.clear()
			night_dokkaebi_spawned = 0
			phase_timer = maxf(phase_timer, 60.0)
			var hp_arr_ab: Array = balance.get_value("walls", "hp_by_tier", [0, 30, 70, 140])
			for wi_ab in range(mini(2, walls.size())):
				if int(walls[wi_ab]["tier"]) <= 0:
					walls[wi_ab]["tier"] = 1
					walls[wi_ab]["max_hp"] = float(hp_arr_ab[1])
					walls[wi_ab]["hp"] = float(hp_arr_ab[1])
			for ui_ab in range(units.size() - 1, -1, -1):
				if int(units[ui_ab]["job"]) == Job.ARCHER:
					units.remove_at(ui_ab)
			for ui_ao in range(units.size() - 1, -1, -1):
				if int(units[ui_ao]["job"]) == Job.OFFICER:
					units.remove_at(ui_ao)
			_spawn_unit(Job.ARCHER, -890.0)
			_spawn_unit(Job.ARCHER, 890.0)
			_spawn_unit(Job.ARCHER, -900.0)
			_spawn_unit(Job.ARCHER, 900.0)
			king_x = -780.0
			add_banner("디버그: 궁수 4명 균등 배치 — 서 2 · 동 2 ( / · \\ 로 시점 이동)", 2.5)
			return true
		"view_east_wall":
			king_x = 780.0
			return true
		"view_west_wall":
			king_x = -780.0
			return true
		"archer_hold_demo":
			# Sprint 27 (22번) 라이브 확인: 야간 전투 중에도 활잡이 슬롯 고정 — 4명이 자기 자리를 지키며 사격,
			# 전투 중 신규 고용된 5번째 활잡이는 서쪽 바깥 슬롯(-890)으로 합류하고 기존 4명은 이동하지 않는다
			if phase != Phase.NIGHT:
				_enter_night()
			tonight_wave_plan.clear()
			wave_spawn_queue = 0
			wave_spawn_index = 0
			dokkaebis.clear()
			phase_timer = maxf(phase_timer, 60.0)
			for wi_ah in range(mini(2, walls.size())):
				walls[wi_ah]["tier"] = 2
				walls[wi_ah]["max_hp"] = 600.0
				walls[wi_ah]["hp"] = 600.0
				walls[wi_ah]["collapsed"] = false
			for ui_ah in range(units.size() - 1, -1, -1):
				var j_ah := int(units[ui_ah]["job"])
				if j_ah == Job.ARCHER or j_ah == Job.OFFICER:
					units.remove_at(ui_ah)
			_spawn_unit(Job.ARCHER, -890.0)
			_spawn_unit(Job.ARCHER, 890.0)
			_spawn_unit(Job.ARCHER, -900.0)
			_spawn_unit(Job.ARCHER, 900.0)
			rebalance_archer_slots()
			# 전투 중 신규 고용된 5번째 활잡이 — 미배정 상태로 들어와 서쪽 바깥 슬롯(-890)으로 합류
			_spawn_unit(Job.ARCHER, -600.0)
			for k_ah in range(2):
				_spawn_dokkaebi(-1, "normal")
				var de_ah: Dictionary = dokkaebis[dokkaebis.size() - 1]
				de_ah["x"] = -1040.0 - float(k_ah) * 8.0
				de_ah["hp"] = 160.0
				de_ah["max_hp"] = 160.0
				de_ah["wall_damage_mult"] = 0.15
				de_ah["from_gate"] = "big"
				_spawn_dokkaebi(1, "normal")
				var de_ah2: Dictionary = dokkaebis[dokkaebis.size() - 1]
				de_ah2["x"] = 1040.0 + float(k_ah) * 8.0
				de_ah2["hp"] = 160.0
				de_ah2["max_hp"] = 160.0
				de_ah2["wall_damage_mult"] = 0.15
				de_ah2["from_gate"] = "big"
			night_dokkaebi_spawned = 40
			king_x = -780.0
			add_banner("디버그: 활잡이 슬롯 고정 — 4명 자리 지킴 + 전투 중 5번째 합류 (서 3 · 동 2)", 2.5)
			return true
		"officer_split_demo":
			# Sprint 27 (23번) 라이브 확인: 무관 2명이 서·동 성벽에 1명씩 — 양쪽 성벽 앞 도깨비를 동시에 막는다
			if phase != Phase.NIGHT:
				_enter_night()
			tonight_wave_plan.clear()
			wave_spawn_queue = 0
			wave_spawn_index = 0
			dokkaebis.clear()
			phase_timer = maxf(phase_timer, 60.0)
			for wi_os in range(mini(2, walls.size())):
				walls[wi_os]["tier"] = 2
				walls[wi_os]["max_hp"] = 600.0
				walls[wi_os]["hp"] = 600.0
				walls[wi_os]["collapsed"] = false
			for ui_os in range(units.size() - 1, -1, -1):
				var j_os := int(units[ui_os]["job"])
				if j_os == Job.ARCHER or j_os == Job.OFFICER:
					units.remove_at(ui_os)
			_spawn_unit(Job.ARCHER, -942.0)
			_spawn_unit(Job.ARCHER, 942.0)
			_spawn_unit(Job.ARCHER, -916.0)
			_spawn_unit(Job.ARCHER, 916.0)
			rebalance_archer_slots()
			_spawn_unit(Job.OFFICER, -872.0)
			_spawn_unit(Job.OFFICER, 872.0)
			rebalance_officer_slots()
			for k_os in range(2):
				_spawn_dokkaebi(-1, "normal")
				var de_os1: Dictionary = dokkaebis[dokkaebis.size() - 1]
				de_os1["x"] = -1038.0 - float(k_os) * 8.0
				de_os1["hp"] = 160.0
				de_os1["max_hp"] = 160.0
				de_os1["wall_damage_mult"] = 0.15
				de_os1["from_gate"] = "big"
				_spawn_dokkaebi(1, "normal")
				var de_os2: Dictionary = dokkaebis[dokkaebis.size() - 1]
				de_os2["x"] = 1038.0 + float(k_os) * 8.0
				de_os2["hp"] = 160.0
				de_os2["max_hp"] = 160.0
				de_os2["wall_damage_mult"] = 0.15
				de_os2["from_gate"] = "big"
			night_dokkaebi_spawned = 40
			king_x = -780.0
			add_banner("디버그: 무관 동·서 분산 — 서 1(-972) · 동 1(+972) 양쪽 성벽 창 찌르기", 2.5)
			return true
		"officer_down_demo":
			# Sprint 28 (24번) 라이브 확인: 서쪽 무관이 쓰러져 누워 있고, 세자가 곁에서 엽전을 주면 일어난다
			if phase == Phase.NIGHT:
				phase = Phase.DAY
				add_banner("디버그: 낮", 1.2)
			phase_timer = maxf(phase_timer, 60.0)
			tonight_wave_plan.clear()
			wave_spawn_queue = 0
			wave_spawn_index = 0
			dokkaebis.clear()
			for wi_od in range(mini(2, walls.size())):
				if int(walls[wi_od]["tier"]) < 1:
					walls[wi_od]["tier"] = 1
				if float(walls[wi_od]["max_hp"]) <= 0.0:
					walls[wi_od]["max_hp"] = 300.0
				walls[wi_od]["hp"] = float(walls[wi_od]["max_hp"])
				walls[wi_od]["collapsed"] = false
			for ui_od in range(units.size() - 1, -1, -1):
				if int(units[ui_od]["job"]) == Job.OFFICER:
					units.remove_at(ui_od)
			_spawn_unit(Job.OFFICER, -872.0)
			_spawn_unit(Job.OFFICER, 872.0)
			rebalance_officer_slots()
			var od_ui := units.size() - 2
			_ensure_officer_stats(units[od_ui])
			_ensure_officer_stats(units[units.size() - 1])
			var od_dummy: Dictionary = {"damage_mult": 1.0, "x": -900.0, "dash_dir": 1.0}
			for _od_hit in range(3):
				_officer_take_hit(od_ui, od_dummy)
			king_x = -822.0
			king_coins = maxi(king_coins, 5)
			add_banner("디버그: 쓰러진 무관 — 곁에서 엽전 떨어뜨리기(스페이스/↓)로 일으킨다", 3.0)
			return true
		"officer_wall_demo":
			# Sprint 26 라이브 확인 (19·21번): 성벽이 서 있을 때 무관이 성벽 안쪽(-972)에서 창으로 찌른다
			if phase != Phase.NIGHT:
				_enter_night()
			tonight_wave_plan.clear()
			wave_spawn_queue = 0
			wave_spawn_index = 0
			dokkaebis.clear()
			night_dokkaebi_spawned = 0
			phase_timer = maxf(phase_timer, 60.0)
			for wi_ow in range(mini(2, walls.size())):
				walls[wi_ow]["tier"] = 2
				walls[wi_ow]["max_hp"] = 600.0
				walls[wi_ow]["hp"] = 600.0
				walls[wi_ow]["collapsed"] = false
			for ui_ow in range(units.size() - 1, -1, -1):
				if int(units[ui_ow]["job"]) == Job.OFFICER:
					units.remove_at(ui_ow)
			_spawn_unit(Job.OFFICER, -820.0)
			for k_ow in range(2):
				_spawn_dokkaebi(-1, "normal")
				var de_ow: Dictionary = dokkaebis[dokkaebis.size() - 1]
				de_ow["x"] = -1040.0 - float(k_ow) * 6.0
				de_ow["hp"] = 60.0
				de_ow["max_hp"] = 60.0
				de_ow["from_gate"] = "big"
			night_dokkaebi_spawned = 40
			king_x = -840.0
			add_banner("디버그: 무관 야간 성벽 안쪽 창 찌르기 (성벽 HP 600)", 2.5)
			return true
		"officer_block_demo":
			# Sprint 26 라이브 확인 (19번): 성벽이 무너지고 도깨비가 안으로 들어오면 무관이 앞에서 몸빵(어그로)
			if phase != Phase.NIGHT:
				_enter_night()
			tonight_wave_plan.clear()
			wave_spawn_queue = 0
			wave_spawn_index = 0
			dokkaebis.clear()
			night_dokkaebi_spawned = 0
			phase_timer = maxf(phase_timer, 60.0)
			if walls.size() >= 1:
				walls[0]["tier"] = 0
				walls[0]["max_hp"] = 0.0
				walls[0]["hp"] = 0.0
				walls[0]["collapsed"] = false
			for ui_ob in range(units.size() - 1, -1, -1):
				if int(units[ui_ob]["job"]) == Job.OFFICER:
					units.remove_at(ui_ob)
			_spawn_unit(Job.OFFICER, -300.0)
			for k_ob in range(1):
				_spawn_dokkaebi(-1, "normal")
				var de_ob: Dictionary = dokkaebis[dokkaebis.size() - 1]
				de_ob["x"] = -430.0 - float(k_ob) * 90.0
				de_ob["hp"] = 60.0
				de_ob["max_hp"] = 60.0
				de_ob["from_gate"] = "big"
			night_dokkaebi_spawned = 40
			king_x = -220.0
			add_banner("디버그: 성벽 붕괴·진입 — 무관 몸빵(어그로) ", 2.5)
			return true
		"gate_squad_demo":
			# Sprint 26 라이브 확인 (20번): 작은 귀문 공략 — 무관 2 + 궁수 지원 2, 남은 궁수 2명은 서·동 1/1 방어 유지
			if phase != Phase.DAY:
				phase = Phase.DAY
				phase_timer = day_duration
				dokkaebis.clear()
				dusk_triggered_today = false
			wave_spawn_queue = 0
			if small_gates.is_empty():
				return false
			var sgx_gs := float(small_gates[0]["x"])
			small_gates[0]["destroyed"] = false
			small_gates[0]["hp"] = 200.0
			small_gates[0]["max_hp"] = 200.0
			for ui_gs in range(units.size() - 1, -1, -1):
				var j_gs := int(units[ui_gs]["job"])
				if j_gs == Job.ARCHER or j_gs == Job.OFFICER:
					units.remove_at(ui_gs)
			_spawn_unit(Job.ARCHER, _inner_wall_x_for_side(-1.0) + float(balance.get_value("squad", "archer_defense_offset", 70.0)))
			_spawn_unit(Job.ARCHER, _inner_wall_x_for_side(1.0) - float(balance.get_value("squad", "archer_defense_offset", 70.0)))
			_spawn_unit(Job.ARCHER, sgx_gs + 430.0)
			_spawn_unit(Job.ARCHER, sgx_gs + 470.0)
			_spawn_unit(Job.OFFICER, sgx_gs + 300.0)
			_spawn_unit(Job.OFFICER, sgx_gs + 340.0)
			king_x = sgx_gs + 360.0
			if command_squad_attack_small_gate(-1):
				add_banner("디버그: 귀문 합동 공략 — 무관 2 · 궁수 지원 2 (본진 방어 궁수 서1·동1 유지)", 2.5)
				return true
			return false
		"lineup_demo":
			# Sprint 33 가독성 검수: 세자·방랑자·백성·활잡이·목수·농민·무관·도깨비를 한 줄로 세운다 (개발자 모드 전용)
			king_x = -600.0
			king_facing = 1.0
			dokkaebis.clear()
			wave_spawn_queue = 0
			wave_spawn_index = 0
			night_dokkaebi_spawned = 0
			tonight_wave_plan.clear()
			for ui_ld in range(units.size() - 1, -1, -1):
				units.remove_at(ui_ld)
			_spawn_unit(Job.VAGRANT, -1150.0)
			_spawn_unit(Job.PEASANT, -1080.0)
			_spawn_unit(Job.ARCHER, -1010.0)
			_spawn_unit(Job.BUILDER, -940.0)
			_spawn_unit(Job.FARMER, -870.0)
			_spawn_unit(Job.OFFICER, -470.0)
			_spawn_unit(Job.OFFICER, -350.0)
			var off_ld_i := 0
			for u_ld in units:
				var jb_ld := int(u_ld.get("job", -1))
				if jb_ld == Job.ARCHER:
					u_ld["attack_timer"] = 0.0
					u_ld["x"] = -1010.0
				elif jb_ld == Job.OFFICER:
					u_ld["attack_timer"] = 0.0
					u_ld["x"] = -470.0 if off_ld_i == 0 else -350.0
					off_ld_i += 1
			var lineup_de := [["weak", -270.0], ["normal", -190.0], ["swift", -120.0], ["flyer", -1260.0]]
			for lv in lineup_de:
				_spawn_dokkaebi(1, str(lv[0]))
				if not dokkaebis.is_empty():
					var de_ld: Dictionary = dokkaebis[dokkaebis.size() - 1]
					de_ld["x"] = float(lv[1])
					de_ld["hp"] = 999.0
					de_ld["max_hp"] = 999.0
					de_ld["stagger_timer"] = 999.0
					de_ld["speed_mult"] = 0.0
			# Sprint 34: 장군도 라인업에 세워 캐릭터 시트 v1 8종을 한눈에 비교한다 (제자리 대기)
			general_present = true
			general["x"] = -545.0
			general["state"] = GeneralState.WARN_IMPULSE
			general["state_timer"] = 99999.0
			general["bubble"] = ""
			debug_lineup_freeze = true
			add_banner("디버그: 가독성 라인업 — 방랑자·백성·활잡이·목수·농민 | 세자·장군 | 무관 | 도깨비", 2.5)
			return true
		"battle":
			# 야간 전투 테스트: 밤으로 전환하고 세자 쪽 성벽 앞에 단단한 도깨비 3마리 배치
			if phase != Phase.NIGHT:
				_enter_night()
			wave_spawn_queue = 0
			wave_spawn_index = 0
			tonight_wave_plan.clear()
			dokkaebis.clear()
			var side0 := -1 if king_x < 0.0 else 1
			var wxi := 0 if side0 < 0 else 1
			var wxp := float(walls[wxi]["x"])
			for k in range(2):
				_spawn_dokkaebi(side0, "normal")
				var de: Dictionary = dokkaebis[dokkaebis.size() - 1]
				de["x"] = wxp + float(side0) * (260.0 + 90.0 * float(k))
				de["hp"] = 12.0
				de["max_hp"] = 12.0
				night_dokkaebi_spawned += 1
			phase_timer = maxf(phase_timer, 60.0)
			add_banner("디버그: 야간 전투 테스트 — 세자 쪽 성벽 앞 도깨비 2마리", 2.0)
			return true
	return false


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
	# Sprint 14: 경고·동반자·어보도둑·까마귀 SFX
	sfx_streams["alert"] = _make_wav(_mix_new(0.85, [
		[_synth_tone(392.0, 0.22, 0.55, 9.0, "square"), 0.0],
		[_synth_tone(311.13, 0.22, 0.55, 9.0, "square"), 0.22],
		[_synth_tone(392.0, 0.36, 0.50, 6.0, "square"), 0.44],
		[_synth_noise(0.12, 0.30, 30.0), 0.0],
	]))
	sfx_streams["bark"] = _make_wav(_mix_new(0.42, [
		[_synth_noise(0.10, 0.65, 55.0, 0.35), 0.0],
		[_synth_tone(196.0, 0.11, 0.55, 26.0, "square"), 0.0],
		[_synth_noise(0.10, 0.60, 55.0, 0.35), 0.18],
		[_synth_tone(174.61, 0.12, 0.52, 24.0, "square"), 0.18],
	]))
	sfx_streams["thief"] = _make_wav(_mix_new(0.55, [
		[_synth_tone(1174.66, 0.10, 0.42, 30.0, "pluck"), 0.0],
		[_synth_tone(987.77, 0.10, 0.40, 30.0, "pluck"), 0.11],
		[_synth_tone(783.99, 0.22, 0.44, 22.0, "pluck"), 0.22],
		[_synth_noise(0.06, 0.22, 60.0), 0.0],
	]))
	sfx_streams["crow"] = _make_wav(_mix_new(0.60, [
		[_synth_noise(0.18, 0.55, 18.0, 0.55), 0.0],
		[_synth_tone(233.08, 0.18, 0.28, 7.0, "square"), 0.02],
		[_synth_noise(0.20, 0.50, 16.0, 0.55), 0.26],
		[_synth_tone(220.0, 0.20, 0.24, 7.0, "square"), 0.28],
	]))
	# Sprint 22: 어보 낙하·탈취 전용 경고 효과음 (하강 경종)
	sfx_streams["seal_drop"] = _make_wav(_mix_new(1.05, [
		[_synth_tone(659.25, 0.30, 0.55, 5.0, "square"), 0.0],
		[_synth_tone(523.25, 0.30, 0.55, 5.0, "square"), 0.18],
		[_synth_tone(392.0, 0.45, 0.60, 4.0, "square"), 0.36],
		[_synth_tone(196.0, 0.45, 0.34, 3.0), 0.0],
		[_synth_noise(0.16, 0.35, 26.0), 0.0],
	]))
	sfx_streams["seal_stolen"] = _make_wav(_mix_new(0.95, [
		[_synth_tone(784.0, 0.16, 0.52, 16.0, "pluck"), 0.0],
		[_synth_tone(659.25, 0.16, 0.52, 16.0, "pluck"), 0.12],
		[_synth_tone(523.25, 0.20, 0.55, 12.0, "pluck"), 0.24],
		[_synth_tone(329.63, 0.40, 0.50, 6.0, "square"), 0.40],
		[_synth_noise(0.10, 0.30, 40.0), 0.0],
	]))
	# Sprint 30 (34번): 탈것 서식지 울음소리 단서 — 가까이 가면 들리는 서식지별 소리
	sfx_streams["mount_bull"] = _make_wav(_mix_new(0.62, [
		[_synth_tone(116.54, 0.55, 0.55, 3.6), 0.0],
		[_synth_tone(87.31, 0.55, 0.36, 3.0), 0.04],
		[_synth_noise(0.30, 0.16, 12.0, 0.7), 0.0],
	]))
	sfx_streams["mount_noru"] = _make_wav(_mix_new(0.55, [
		[_synth_tone(523.25, 0.22, 0.34, 10.0, "pluck"), 0.0],
		[_synth_tone(659.25, 0.26, 0.30, 9.0, "pluck"), 0.16],
		[_synth_tone(440.0, 0.20, 0.22, 12.0, "pluck"), 0.30],
	]))
	sfx_streams["mount_tiger"] = _make_wav(_mix_new(0.80, [
		[_synth_tone(73.42, 0.72, 0.60, 2.2), 0.0],
		[_synth_tone(110.0, 0.55, 0.30, 3.0), 0.06],
		[_synth_noise(0.62, 0.30, 6.0, 0.8), 0.0],
	]))
	sfx_streams["mount_haetae"] = _make_wav(_mix_new(0.95, [
		[_synth_tone(659.25, 0.55, 0.34, 4.0), 0.0],
		[_synth_tone(987.77, 0.55, 0.24, 4.6), 0.06],
		[_synth_tone(1318.5, 0.45, 0.16, 5.5), 0.12],
	]))
	# Sprint 34A: 시간 신호 소리(닭 울음·부엉이) — 절차적 합성만 사용, 번들 오디오 파일 0
	_build_time_signal_sfx()


func _build_time_signal_sfx() -> void:
	# 닭 울음 '꼬-끼-오-오' — 짧은 상승 3음 + 길게 떨어지는 2음 (2배음·숨소리 섞음)
	sfx_streams["rooster"] = _make_wav(_mix_new(1.55, [
		[_synth_tone(494.0, 0.10, 0.42, 9.0, "pluck"), 0.0],
		[_synth_tone(988.0, 0.08, 0.20, 16.0, "sine"), 0.0],
		[_synth_noise(0.05, 0.10, 40.0, 0.6), 0.0],
		[_synth_tone(587.33, 0.10, 0.46, 8.0, "pluck"), 0.17],
		[_synth_tone(1174.66, 0.08, 0.22, 15.0, "sine"), 0.17],
		[_synth_tone(659.25, 0.20, 0.55, 5.5, "pluck"), 0.34],
		[_synth_tone(1318.5, 0.16, 0.26, 8.0, "sine"), 0.34],
		[_synth_tone(880.0, 0.30, 0.60, 3.6, "pluck"), 0.58],
		[_synth_tone(1760.0, 0.24, 0.24, 5.0, "sine"), 0.58],
		[_synth_tone(783.99, 0.26, 0.50, 4.6, "pluck"), 0.92],
		[_synth_tone(1567.98, 0.20, 0.20, 6.0, "sine"), 0.92],
		[_synth_tone(698.46, 0.30, 0.36, 4.2, "pluck"), 1.20],
	]))
	# 부엉이 '부-엉' — 낮고 둥근 두 음 + 옅은 숨결
	sfx_streams["owl"] = _make_wav(_mix_new(2.0, [
		[_synth_tone(349.23, 0.50, 0.42, 3.2, "sine"), 0.0],
		[_synth_tone(174.61, 0.50, 0.20, 3.2, "sine"), 0.0],
		[_synth_noise(0.40, 0.05, 6.0, 0.92), 0.0],
		[_synth_tone(311.13, 0.85, 0.40, 2.2, "sine"), 0.55],
		[_synth_tone(155.56, 0.85, 0.18, 2.2, "sine"), 0.55],
		[_synth_noise(0.60, 0.05, 5.0, 0.92), 0.55],
	]))


func _pick_owl_interval() -> float:
	var lo := float(balance.get_value("time_signals", "owl_min_interval_sec", 18.0))
	var hi := float(balance.get_value("time_signals", "owl_max_interval_sec", 30.0))
	if hi < lo:
		hi = lo
	return randf_range(lo, hi)


func _owl_total_dur() -> float:
	return float(balance.get_value("time_signals", "owl_fade_in_sec", 1.4)) + float(balance.get_value("time_signals", "owl_hold_sec", 0.5)) + float(balance.get_value("time_signals", "owl_fade_out_sec", 1.8))


func _owl_fade_env(elapsed: float) -> float:
	# 서서히 커지고(smoothstep) → 잠시 유지 → 서서히 작아지는 포락선
	var fi := maxf(0.05, float(balance.get_value("time_signals", "owl_fade_in_sec", 1.4)))
	var hold := maxf(0.0, float(balance.get_value("time_signals", "owl_hold_sec", 0.5)))
	var fo := maxf(0.05, float(balance.get_value("time_signals", "owl_fade_out_sec", 1.8)))
	if elapsed <= 0.0 or elapsed >= fi + hold + fo:
		return 0.0
	if elapsed < fi:
		var t := elapsed / fi
		return t * t * (3.0 - 2.0 * t)
	if elapsed < fi + hold:
		return 1.0
	var t2 := (elapsed - fi - hold) / fo
	return 1.0 - t2 * t2 * (3.0 - 2.0 * t2)


func _ensure_time_signal_player() -> void:
	if owl_player != null or is_headless_test:
		return
	owl_player = AudioStreamPlayer.new()
	owl_player.name = "OwlPlayer"
	add_child(owl_player)
	owl_player.volume_db = -80.0


func _trigger_rooster() -> void:
	if rooster_crowed_tonight:
		return
	# 음소거·음량 0이면 울리지 않는다 (설정 준수)
	if sfx_muted or get_volume_linear() <= 0.0:
		return
	rooster_crowed_tonight = true
	rooster_play_count += 1
	play_sfx("rooster")
	time_signal_events.append({"kind": "rooster", "day": day, "phase": int(phase), "t": time_signal_clock})
	if time_signal_events.size() > 16:
		time_signal_events.pop_front()


func _trigger_owl() -> void:
	if sfx_muted or get_volume_linear() <= 0.0:
		return
	owl_active = true
	owl_elapsed = 0.0
	owl_env = 0.0
	owl_play_count += 1
	time_signal_events.append({"kind": "owl", "day": day, "phase": int(phase), "t": time_signal_clock})
	if time_signal_events.size() > 16:
		time_signal_events.pop_front()
	if not is_headless_test and audio_unlocked and owl_player != null and sfx_streams.has("owl"):
		owl_player.stream = sfx_streams["owl"]
		owl_player.volume_db = -80.0
		if owl_player.is_inside_tree():
			owl_player.play()


func get_time_signal_volume_db(kind: String) -> float:
	# 시간 신호 전용 음량 (음소거·음량 단계 준수, 부엉이는 페이드 엔벨로프 곱)
	var v := get_volume_linear()
	if v <= 0.0:
		return -80.0
	if kind == "owl":
		var ov := float(balance.get_value("time_signals", "owl_volume", 0.22))
		return linear_to_db(maxf(0.0001, v * ov * maxf(0.0001, owl_env)))
	var rv := float(balance.get_value("time_signals", "rooster_volume", 0.42))
	return linear_to_db(maxf(0.0001, v * rv))


func _update_owl_player_volume() -> void:
	if owl_player != null:
		owl_player.volume_db = get_time_signal_volume_db("owl")


func _update_time_signals(delta: float) -> void:
	time_signal_clock += delta
	# ① 닭 울음 — NIGHT 종료 rooster_lead_sec(4.5초) 전에 하루 1회 (해 뜨기 직전 미리 알림)
	var lead := float(balance.get_value("time_signals", "rooster_lead_sec", 4.5))
	if phase == Phase.NIGHT and not rooster_crowed_tonight and phase_timer <= lead:
		_trigger_rooster()
	# ② 부엉이 — DUSK_WARNING·NIGHT에만, 18~30초 랜덤 간격으로 드물게
	if phase == Phase.DUSK_WARNING or phase == Phase.NIGHT:
		if not owl_schedule_active:
			owl_schedule_active = true
			owl_last_gap = _pick_owl_interval()
			owl_timer = owl_last_gap
		owl_timer -= delta
		if owl_timer <= 0.0 and not owl_active:
			_trigger_owl()
			owl_last_gap = _pick_owl_interval()
			owl_timer = owl_last_gap
	else:
		owl_schedule_active = false
	# ③ 부엉이 페이드 엔벨로프 (서서히 커지고 → 잠시 유지 → 서서히 작아짐)
	if owl_active:
		owl_elapsed += delta
		owl_env = _owl_fade_env(owl_elapsed)
		if owl_elapsed >= _owl_total_dur():
			owl_active = false
			owl_env = 0.0
			if owl_player != null:
				owl_player.stop()
		_update_owl_player_volume()


func _synth_bgm(events: Array, total_beats: float, beat_sec: float, drone_freqs: Array, wind_amp: float, note_decay: float = 4.4, pad_gain: float = 0.075) -> PackedFloat32Array:
	var dur := total_beats * beat_sec
	var n := int(dur * float(AUDIO_RATE))
	var buf := PackedFloat32Array()
	buf.resize(n)
	# plucked melody notes (가야금 느낌) — Sprint 13: 더 잔잔하고 서정적인 감쇠
	for ev in events:
		var f := float(ev[1])
		var start := int(float(ev[0]) * beat_sec * float(AUDIO_RATE))
		var dur_s := float(ev[2]) * beat_sec
		var amp := float(ev[3]) if ev.size() > 3 else 0.34
		var note := _synth_tone(f, dur_s + 0.5, amp, note_decay, "pluck")
		_mix_into(buf, note, start)
		if f > 300.0:
			_mix_into(buf, _synth_tone(f * 0.5, dur_s + 0.65, amp * 0.38, note_decay * 0.8, "sine"), start)
	# drone pad (integer cycles so the loop is seamless)
	for df in drone_freqs:
		var f2 := float(df)
		var cycles := maxf(1.0, round(f2 * dur))
		var w := TAU * cycles / float(n)
		var ph := 0.0
		for i in range(n):
			var t := float(i) / float(AUDIO_RATE)
			var trem := 0.60 + 0.22 * sin(TAU * 0.09 * t)
			buf[i] += sin(ph) * pad_gain * trem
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
	# Sprint 13: 더 잔잔하고 서정적으로 — 낮 평조 (G4 A4 C5 D5 E5) 60 BPM, 부드러운 감쇠·낮은 음역 중심
	var day_notes := [
		[0.0, 392.0, 1.5, 0.20], [1.5, 440.0, 1.5, 0.18], [3.0, 523.25, 2.0, 0.20], [5.0, 440.0, 1.0, 0.16],
		[6.0, 587.33, 1.5, 0.18], [7.5, 523.25, 1.5, 0.17], [9.0, 440.0, 2.5, 0.19],
		[12.0, 659.25, 1.2, 0.15], [13.2, 587.33, 1.2, 0.15], [14.4, 523.25, 1.4, 0.16],
		[0.0, 196.0, 3.0, 0.16], [4.0, 261.63, 3.0, 0.14], [8.0, 196.0, 3.0, 0.16], [12.0, 293.66, 3.0, 0.14],
	]
	bgm_day_stream = _make_wav(_synth_bgm(day_notes, 16.0, 60.0 / 60.0, [196.0, 293.66], 0.0, 2.6, 0.085), true)
	# 밤: 계면조 (A3 C4 D4 E4 G4) 44 BPM — 낮은 음역의 고요한 선율 + 은은한 바람
	var night_notes := [
		[0.0, 220.0, 2.4, 0.19], [2.4, 261.63, 1.4, 0.16], [3.8, 293.66, 1.4, 0.16],
		[5.2, 329.63, 2.4, 0.17], [7.6, 293.66, 2.0, 0.15],
		[9.6, 261.63, 2.0, 0.15], [11.6, 220.0, 2.8, 0.18],
		[14.4, 196.0, 2.0, 0.16],
		[0.0, 110.0, 3.5, 0.22], [8.0, 164.81, 3.5, 0.18],
	]
	bgm_night_stream = _make_wav(_synth_bgm(night_notes, 16.0, 60.0 / 44.0, [110.0, 164.81], 0.055, 2.2, 0.085), true)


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
	_ensure_bgm_players()
	_ensure_time_signal_player()
	if bgm_players.is_empty():
		return
	_update_bgm_for_phase(true)
	_apply_audio_volume()


func get_bgm_gain(idx: int) -> float:
	if not bgm_fading:
		return 1.0 if idx == bgm_active else 0.0
	var t := clampf(bgm_fade_t, 0.0, 1.0)
	var smooth := t * t * (3.0 - 2.0 * t)
	return smooth if idx == bgm_active else (1.0 - smooth)


func _update_bgm_for_phase(force: bool = false) -> void:
	if not audio_unlocked:
		return
	if bgm_players.is_empty():
		_ensure_bgm_players()
	var want := "night" if (phase == Phase.NIGHT or phase == Phase.DUSK_WARNING) else "day"
	# Sprint 14: 붉은 달 전날 후반부 징조 — 낮 음악이 밤 톤(계면조)으로 미리 바뀜
	if phase == Phase.DAY and day > 1 and is_blood_moon_eve(day):
		var ratio := float(balance.get_value("blood_moon", "eve_music_from_ratio", 0.5))
		if phase_timer <= day_duration * ratio:
			want = "night"
	if want == bgm_current:
		if force and bgm_players.size() > 0:
			var cur := bgm_players[bgm_active]
			if cur.stream == null:
				cur.stream = bgm_night_stream if want == "night" else bgm_day_stream
			if not cur.playing and cur.stream != null and cur.is_inside_tree():
				cur.play()
		return
	# 첫 재생이면 페이드 없이 바로 시작, 이후 전환은 두 플레이어 크로스페이드
	var was_empty := bgm_current == ""
	bgm_prev = bgm_current
	bgm_current = want
	bgm_fade_duration = float(balance.get_value("audio", "bgm_crossfade_sec", 3.0))
	if bgm_players.is_empty():
		bgm_active = 0
		bgm_fade_t = 1.0
		bgm_fading = false
		bgm_gains = [1.0, 0.0]
		return
	var new_idx := 0 if was_empty else (1 - bgm_active)
	var old_idx := bgm_active
	bgm_active = new_idx
	var new_stream: AudioStreamWAV = bgm_night_stream if want == "night" else bgm_day_stream
	if was_empty or force:
		bgm_players[new_idx].stream = new_stream
		bgm_players[new_idx].volume_db = -80.0
		if bgm_players[new_idx].is_inside_tree():
			bgm_players[new_idx].play()
		if not was_empty and old_idx != new_idx:
			bgm_players[old_idx].stop()
		bgm_fading = false
		bgm_fade_t = 1.0
		bgm_gains = [1.0, 0.0]
		_apply_audio_volume()
		return
	bgm_players[new_idx].stream = new_stream
	bgm_players[new_idx].volume_db = -80.0
	if bgm_players[new_idx].is_inside_tree():
		bgm_players[new_idx].play()
	bgm_fade_t = 0.0
	bgm_fading = true
	_apply_audio_volume()


func _step_bgm_crossfade(delta: float) -> void:
	if not bgm_fading:
		return
	var dur := maxf(0.05, float(balance.get_value("audio", "bgm_crossfade_sec", bgm_fade_duration)))
	bgm_fade_t = minf(1.0, bgm_fade_t + delta / dur)
	if bgm_fade_t >= 1.0:
		bgm_fading = false
		var old_idx := 1 - bgm_active
		if old_idx >= 0 and old_idx < bgm_players.size():
			bgm_players[old_idx].stop()
		bgm_gains = [1.0, 0.0]
		if bgm_active == 1:
			bgm_gains = [0.0, 1.0]
	_apply_audio_volume()


func get_volume_linear() -> float:
	if sfx_muted:
		return 0.0
	var steps: Array = balance.get_value("audio", "volume_steps", [0.0, 0.35, 0.7, 1.0])
	var i := clampi(volume_step, 0, steps.size() - 1)
	return float(steps[i])


func _apply_audio_volume() -> void:
	var v := get_volume_linear()
	var master := float(balance.get_value("audio", "bgm_master_gain", 0.62))
	for i in range(bgm_players.size()):
		var g := get_bgm_gain(i)
		bgm_players[i].volume_db = linear_to_db(maxf(0.0001, v * master * maxf(0.0001, g)))
	if bgm_player != null and bgm_players.is_empty():
		bgm_player.volume_db = linear_to_db(maxf(0.0001, v * master))
	for p in sfx_players:
		p.volume_db = linear_to_db(maxf(0.0001, v * 0.90))
	if owl_player != null:
		owl_player.volume_db = get_time_signal_volume_db("owl")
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
	if is_game_over or (is_victory and not post_victory_explore) or king_coins <= 0:
		return false
	king_coins -= 1
	pouch_ui_trigger("drop", -1)
	has_dropped_once = true
	drop_fx_list.append({"x": king_x, "age": 0.0})
	_spawn_particles("spark", king_x, 3)
	play_sfx("coin")
	# Sprint 18: 엽전은 바닥에 물리적으로 떨어진다 — 비용 슬롯 지불 / 도깨비 미끼(뇌물)
	_spawn_single_coin(king_x, 0.0, "bait", 0.0)
	_resolve_coin_interaction(dropped_coins.size() - 1)
	return true


func _reject_coin_banner(text: String, dur: float = 2.0) -> void:
	# 지불 거부: 엽전은 바닥에 그대로 남는다 (물가 손실 없음)
	add_banner(text, dur)


func _find_downed_officer_near(x_pos: float) -> int:
	# Sprint 28 (24번): 엽전을 준 자리 반경(revive_radius) 안에 쓰러져 누운 무관
	var r := float(balance.get_value("officer", "revive_radius", 60.0))
	var best := -1
	var best_d := r
	for ui in range(units.size()):
		var u: Dictionary = units[ui]
		if int(u["job"]) != Job.OFFICER:
			continue
		_ensure_officer_stats(u)
		if not bool(u.get("downed", false)):
			continue
		var d := absf(float(u["x"]) - x_pos)
		if d <= best_d:
			best_d = d
			best = ui
	return best


func _try_revive_officer_with_coin(cx: float, coin: Dictionary) -> bool:
	# Sprint 28 (24번): 세자가 쓰러진 무관 곁에서 엽전을 떨어뜨리면 그 엽전을 바쳐 부활시킨다
	var ui := _find_downed_officer_near(cx)
	if ui == -1:
		return false
	var u: Dictionary = units[ui]
	var cost := get_officer_revive_cost()
	u["revive_coins"] = clampi(int(u.get("revive_coins", 0)) + 1, 0, cost + 1)
	coin["claimed"] = true
	_on_coin_paid(cx)
	if int(u["revive_coins"]) >= cost:
		_revive_officer(ui)
	else:
		add_banner("무관 회복 엽전 %d/%d닢 — 하나 더 주세요" % [int(u["revive_coins"]), cost], 1.8)
	return true


func _revive_officer(ui: int) -> void:
	if ui < 0 or ui >= units.size():
		return
	var u: Dictionary = units[ui]
	if int(u["job"]) != Job.OFFICER:
		return
	_ensure_officer_stats(u)
	var ratio := clampf(float(balance.get_value("officer", "revive_hp_ratio", 1.0)), 0.01, 1.0)
	u["downed"] = false
	u["hp"] = maxf(1.0, float(u["max_hp"]) * ratio)
	u["revive_coins"] = 0
	u["officer_mode"] = "idle"
	u["attack_timer"] = 0.0
	u["regen_delay"] = 0.0
	add_banner("무관이 엽전을 받고 다시 일어났습니다! (HP %d/%d)" % [int(ceil(float(u["hp"]))), int(float(u["max_hp"]))], 2.4)
	_spawn_particles("spark", float(u["x"]), 14)
	play_sfx("coin")


func _resolve_coin_interaction(idx: int) -> void:
	if idx < 0 or idx >= dropped_coins.size():
		return
	var coin: Dictionary = dropped_coins[idx]
	if coin.get("claimed", false):
		return
	var cx: float = float(coin["x"])

	# Sprint 28 (24번): 쓰러진 무관 회복 — 다른 비용 슬롯·뇌물보다 먼저
	if _try_revive_officer_with_coin(cx, coin):
		return

	# Hidden piece: Old Tree (고목)
	if not hidden_tree.get("opened", false) and absf(float(hidden_tree["x"]) - cx) <= 60.0:
		hidden_tree["coins"] = int(hidden_tree["coins"]) + 1
		coin["claimed"] = true
		_on_coin_paid(cx)
		if int(hidden_tree["coins"]) >= int(hidden_tree["cost"]):
			hidden_tree["opened"] = true
			has_protection_talisman = true
			_autosave("hidden_old_tree_opened")
		return

	# Hidden piece 2: 오래된 성황당 (영구 축복 + 일시 사기)
	if not hidden_shrine.is_empty() and not bool(hidden_shrine.get("opened", false)) and absf(float(hidden_shrine["x"]) - cx) <= 55.0:
		hidden_shrine["coins"] = int(hidden_shrine["coins"]) + 1
		coin["claimed"] = true
		_on_coin_paid(cx)
		if int(hidden_shrine["coins"]) >= int(hidden_shrine["cost"]):
			hidden_shrine["opened"] = true
			shrine_blessing = true
			morale_timer = float(balance.get_value("hidden_shrine", "morale_sec", 15.0))
			add_banner("오래된 성황당 축복! 전 유닛 공격력 +10% · 공격속도 향상", 3.5)
			_spawn_particles("spark", cx, 18)
			_autosave("hidden_shrine_opened")
		return

	# Town center upgrade (본진: 모닥불 -> 궁궐 문 -> 궁궐) — 결제 후 목수가 건축
	if can_upgrade_town() and absf(float(town_center["x"]) - cx) <= 55.0:
		if bool(town_center.get("constructing", false)):
			_reject_coin_banner("본진 공사 중입니다 — 목수가 완성할 때까지 기다리세요")
			return
		var next_t := get_town_tier() + 1
		var cost_t := get_town_upgrade_cost(next_t)
		coin["claimed"] = true
		_on_coin_paid(cx)
		town_center["coins"] = int(town_center["coins"]) + 1
		if int(town_center["coins"]) >= cost_t:
			town_center["coins"] = 0
			_begin_construction(town_center, "town_tier_%d" % next_t, next_t)
			add_banner("본진 공사 시작 — 목수가 짓습니다 (%.1f초 · 목수가 많을수록 빠름)" % float(town_center["build_sec"]), 3.0)
		return

	# Fire cart site (화차 -> 신기전)
	for fc in fire_carts:
		if absf(float(fc["x"]) - cx) <= 55.0:
			# Sprint 34 Fix: 화차 터가 성벽 안쪽 40px로 전진해 성벽과 55px 안에 함께 들 수 있다 — 둘 다 가깝으면 더 가까운 쪽이 받는다
			var fc_d := absf(float(fc["x"]) - cx)
			var wall_closer := false
			for w_chk in walls:
				var w_d_chk := absf(float(w_chk["x"]) - cx)
				if w_d_chk <= 55.0 and w_d_chk < fc_d - 0.001:
					wall_closer = true
					break
			if wall_closer:
				continue
			var ft := int(fc["tier"])
			var next_ft := ft + 1
			var tiers: Array = balance.get_value("fire_cart", "tiers", [])
			if next_ft < tiers.size() and is_fire_cart_unlocked(next_ft):
				if bool(fc.get("constructing", false)):
					_reject_coin_banner("화차 공사 중입니다 — 목수가 완성할 때까지 기다리세요")
					return
				var cost_f := get_fire_cart_cost(next_ft)
				coin["claimed"] = true
				_on_coin_paid(cx)
				fc["coins"] = int(fc["coins"]) + 1
				if int(fc["coins"]) >= cost_f:
					fc["coins"] = 0
					_begin_construction(fc, "fire_cart_tier_%d" % next_ft, next_ft)
					add_banner("화차 공사 시작 — 목수가 짓습니다 (%.1f초)" % float(fc["build_sec"]), 2.5)
				return

	# 조선소 · 판옥선 수리 (단계별 엽전 투입: 4+4+4 = 12엽전)
	if not shipyard.is_empty() and absf(float(shipyard["x"]) - cx) <= 60.0:
		var ship_stages: Array = shipyard.get("stages", [])
		var s_stage := int(shipyard.get("stage", 0))
		if s_stage < ship_stages.size():
			var scost := int((ship_stages[s_stage] as Dictionary).get("cost", 4))
			shipyard["coins"] = int(shipyard.get("coins", 0)) + 1
			coin["claimed"] = true
			_on_coin_paid(cx)
			if int(shipyard["coins"]) >= scost:
				shipyard["coins"] = 0
				shipyard["stage"] = s_stage + 1
				var slbl := str((ship_stages[s_stage] as Dictionary).get("label", "수리"))
				_spawn_particles("build", cx, 12)
				play_sfx("build")
				if int(shipyard["stage"]) >= ship_stages.size():
					add_banner("판옥선 수리 완료! 이 섬의 귀문을 봉인하고 월드맵(M)에서 출항하세요!", 4.0)
				else:
					add_banner("판옥선 %d/%d단계 완료: %s" % [int(shipyard["stage"]), ship_stages.size(), slbl], 3.0)
				_autosave("ship_repair_stage%d" % int(shipyard["stage"]))
			return

	# 탈것 발견 지대 (해태 석상 제단 / 청룡 연못) — 해금 비용은 옥
	for ms in _mount_sites_runtime:
		if absf(float(ms["x"]) - cx) <= 70.0:
			var mid := str(ms["id"])
			coin["claimed"] = true
			if not _is_mount_discovered(mid):
				_set_mount_discovered(mid, true)
				add_banner("%s 발견! 옥 %d개를 바치면 %s 강림 (좌하단 [봉헌] 버튼)" % [str(ms["label"]), int(ms["cost"]), _mount_label(mid)], 3.5)
				_autosave("discover_%s" % mid)
			add_yeopjeon(1)
			if not _is_mount_unlocked(mid):
				var lock_txt_c := get_mount_site_lock_reason(mid)
				if lock_txt_c != "":
					add_banner("%s — %s" % [str(ms["label"]), lock_txt_c], 2.5)
				else:
					add_banner("%s — 봉헌 %d/%d (가진 옥 %d·금고 %d) · 좌하단 [봉헌] 버튼으로 옥 1개씩" % [str(ms["label"]), int(ms.get("paid_jades", 0)), int(ms["cost"]), king_jades, vault_jades], 2.8)
			return

	# 탐험 랜드마크 (폐허 / 약수터 / 봉화대 / 뱃길 등대)
	for lm in landmarks:
		if not lm.get("opened", false) and absf(float(lm["x"]) - cx) <= 60.0:
			lm["coins"] = int(lm["coins"]) + 1
			coin["claimed"] = true
			_on_coin_paid(cx)
			if int(lm["coins"]) >= int(lm["cost"]):
				_open_landmark(lm)
			return

	# Sprint 14: 행상인 봇짐 — 엽전 떨어뜨리기로도 결제 (기존 보부상 겜블 스탠드)
	if not peddler.is_empty() and absf(float(peddler["x"]) - cx) <= 60.0:
		if not get_peddler_active():
			add_banner("행상인은 숲이 사라진 뒤 짐을 싸서 떠났습니다", 2.2)
			return
		if int(peddler.get("purchases_today", 0)) >= int(peddler.get("daily_limit", 3)):
			add_banner("행상인: 오늘은 장사를 마쳤습니다 (내일 다시)", 2.0)
			return
		if float(peddler.get("cooldown_left", 0.0)) > 0.0:
			add_banner("행상인: 잠시 후 다시 오세요 (%.0f초)" % float(peddler["cooldown_left"]), 2.0)
			return
		peddler["coins"] = int(peddler.get("coins", 0)) + 1
		coin["claimed"] = true
		_on_coin_paid(cx)
		if int(peddler["coins"]) >= int(peddler.get("cost", 3)):
			peddler["coins"] = 0
			var res: Dictionary = open_peddler_bundle("", true)
			if bool(res.get("ok", false)):
				add_banner(last_peddler_result, 2.2)
		return

	# 외곽 전초기지 건설 (결제 → 목수 건축)
	for op in outposts:
		if absf(float(op["x"]) - cx) <= 55.0:
			if bool(op.get("built", false)):
				continue
			if bool(op.get("site_ready", false)) or bool(op.get("constructing", false)):
				_reject_coin_banner("%s 공사 중입니다 — 목수가 완성할 때까지 기다리세요" % str(op["label"]))
				return
			if not is_sector_unlocked_at(float(op["x"])) or get_town_tier() < int(op.get("required_town_tier", 2)):
				_reject_coin_banner("%s: 건설에는 본진 %d단계가 필요합니다" % [str(op["label"]), int(op.get("required_town_tier", 2))], 2.5)
				return
			coin["claimed"] = true
			_on_coin_paid(cx)
			op["coins"] = int(op["coins"]) + 1
			if int(op["coins"]) >= int(op["cost"]):
				op["coins"] = 0
				op["site_ready"] = true
				_begin_construction(op, "outpost", 0)
				add_banner("%s 자재 준비 완료 — 목수가 %.0f초 동안 지어야 완공됩니다 (목수 많을수록 단축 · 밤에는 중단)" % [str(op["label"]), float(op["build_sec"])], 4.0)
				_spawn_particles("build", cx, 8)
				play_sfx("build")
				_autosave("ready_%s" % str(op["id"]))
			return

	# 삽살개 동반자 (경고견)
	if not companion_site.is_empty() and absf(float(companion_site["x"]) - cx) <= 60.0:
		coin["claimed"] = true
		if not companion_discovered:
			companion_discovered = true
			add_banner("%s 발견! 엽전 %d닢을 바치면 삽살개가 동반자가 됩니다" % [str(companion_site["label"]), int(companion_site["cost"])], 3.5)
			_autosave("discover_sapsal")
		if has_sapsal:
			add_yeopjeon(1)
			return
		companion_site["coins"] = int(companion_site.get("coins", 0)) + 1
		_on_coin_paid(cx)
		if int(companion_site["coins"]) >= int(companion_site["cost"]):
			companion_site["coins"] = 0
			has_sapsal = true
			add_banner("삽살개가 동반자가 되었습니다! 밤이 오기 전 위협의 방향과 규모를 미리 짖어 알려줍니다.", 4.0)
			play_sfx("bark")
			_spawn_particles("spark", cx, 18)
			_autosave("unlock_sapsal")
		return

	# 보석 상자(옥) — 먼 유적, 유한 획득
	# Sprint 24: 섬 고유 보장 옥 획득처 (섬마다 하나 · 왼쪽 근교)
	if not island_jade_site.is_empty() and not bool(island_jade_site.get("opened", false)) and absf(float(island_jade_site["x"]) - cx) <= 60.0:
		var iscost := int(island_jade_site.get("cost", 2))
		island_jade_site["coins"] = int(island_jade_site.get("coins", 0)) + 1
		coin["claimed"] = true
		_on_coin_paid(cx)
		if int(island_jade_site["coins"]) >= iscost:
			island_jade_site["coins"] = 0
			island_jade_site["opened"] = true
			var igot := int(island_jade_site.get("jades", 2))
			grant_jades(igot)
			add_banner("%s 개방! 옥 %d개를 얻었습니다 (소지 옥 %d · 금고 %d)" % [str(island_jade_site["label"]), igot, king_jades, vault_jades], 3.5)
			_spawn_particles("spark", cx, 18)
			play_sfx("win")
			_autosave("open_island_%s" % str(island_jade_site.get("id", "")))
		else:
			add_banner("%s — %d/%d엽전" % [str(island_jade_site["label"]), int(island_jade_site["coins"]), iscost], 1.6)
		return

	# Sprint 24: 섬 고유 이벤트 (이야기 조각 · 임시 버프 · 옥 · 엽전 변주)
	for iev in island_events:
		if bool(iev.get("completed", false)):
			continue
		if absf(float(iev["x"]) - cx) <= 70.0:
			var icost2 := int(iev.get("cost", 1))
			iev["coins"] = int(iev.get("coins", 0)) + 1
			coin["claimed"] = true
			_on_coin_paid(cx)
			if int(iev["coins"]) >= maxi(1, icost2):
				iev["coins"] = 0
				_complete_island_event(iev)
			else:
				add_banner("%s — %d/%d엽전" % [str(iev["label"]), int(iev["coins"]), icost2], 1.6)
			return

	for ch in jade_chests:
		if not bool(ch.get("opened", false)) and absf(float(ch["x"]) - cx) <= 55.0:
			var ccost := int(ch.get("cost", 2))
			ch["coins"] = int(ch.get("coins", 0)) + 1
			coin["claimed"] = true
			_on_coin_paid(cx)
			if int(ch["coins"]) >= ccost:
				ch["coins"] = 0
				ch["opened"] = true
				var got := int(ch.get("jades", 3))
				grant_jades(got)
				add_banner("%s 개방! 옥 %d개를 얻었습니다 (소지 옥 %d · 금고 %d)" % [str(ch["label"]), got, king_jades, vault_jades], 3.5)
				_spawn_particles("spark", cx, 18)
				play_sfx("win")
				_autosave("open_%s" % str(ch.get("id", "")))
			return

	# 확장 맵 탐험 이벤트 (거리 비례 보상 — 보상 엽전은 바닥에 물리 엽전으로)
	for ev in exploration_events:
		if bool(ev.get("completed", false)) or str(ev.get("kind", "")) == "ambush":
			continue
		if absf(float(ev["x"]) - cx) <= 70.0:
			var ecost := int(ev.get("cost", 0))
			if ecost <= 0:
				continue
			ev["coins"] = int(ev.get("coins", 0)) + 1
			coin["claimed"] = true
			_on_coin_paid(cx)
			if int(ev["coins"]) >= ecost:
				ev["coins"] = 0
				_complete_exploration_event(ev)
			else:
				add_banner("%s — %d/%d엽전" % [str(ev["label"]), int(ev["coins"]), ecost], 1.6)
			return

	# 채석장 — 엽전으로 열면 석벽·석탑 기술 해금
	if not quarry.is_empty() and not bool(quarry.get("opened", false)) and absf(float(quarry["x"]) - cx) <= 65.0:
		quarry["coins"] = int(quarry.get("coins", 0)) + 1
		coin["claimed"] = true
		_on_coin_paid(cx)
		if int(quarry["coins"]) >= int(quarry.get("cost", 10)):
			quarry["coins"] = 0
			quarry["opened"] = true
			has_quarry_tech = true
			add_banner("채석장 개방! 석재 기술 해금 — 석벽(Lv.2·Lv.3)과 석탑 망루(Lv.2)를 세울 수 있습니다", 4.0)
			_spawn_particles("build", cx, 16)
			play_sfx("build")
			_autosave("open_quarry")
		return

	# Recruit vagrant
	for u in units:
		if int(u["job"]) == Job.VAGRANT and absf(float(u["x"]) - cx) <= 70.0:
			u["job"] = Job.PEASANT
			u["home_x"] = 0.0
			u["carry_coins"] = mini(1, int(u.get("carry_coins", 0)))
			coin["claimed"] = true
			_on_coin_paid(cx)
			return

	# Buy tool at shop
	for shop in shops:
		if absf(float(shop["x"]) - cx) <= 50.0:
			shop["stock"] = int(shop["stock"]) + 1
			coin["claimed"] = true
			_on_coin_paid(cx)
			_assign_shop_tools()
			return

	# Upgrade wall — 결제 후 목수가 건축 (즉시 완성 아님)
	for w in walls:
		if absf(float(w["x"]) - cx) <= 55.0:
			# Sprint 34 Fix: 더 가까운 화차 터가 있으면 성벽 대신 화차가 받는다
			var w_d := absf(float(w["x"]) - cx)
			var fc_closer := false
			for fc_chk in fire_carts:
				var fc_d_chk := absf(float(fc_chk["x"]) - cx)
				if fc_d_chk <= 55.0 and fc_d_chk < w_d - 0.001:
					fc_closer = true
					break
			if fc_closer:
				continue
			var w_is_outer := bool(w.get("outer", false))
			if w_is_outer and not is_outer_wall_unlocked(w):
				_reject_coin_banner("%s — %s" % [str(w.get("label", "외성 터")), get_outer_wall_lock_reason(w)], 2.6)
				return
			var tier := int(w["tier"])
			if tier >= 3:
				continue
			if bool(w.get("constructing", false)):
				_reject_coin_banner("성벽 공사 중입니다 — 목수가 완성할 때까지 기다리세요")
				return
			if not can_upgrade_wall_to(tier + 1):
				if not has_quarry_tech and tier + 1 >= 2:
					_reject_coin_banner("석벽은 채석장 기술이 필요합니다 — 먼 서쪽 외곽의 채석장을 열어 석재 기술을 해금하세요")
				else:
					_reject_coin_banner("석벽 Lv.%d는 본진 %d단계가 필요합니다" % [tier + 1, int(balance.get_value("town_center", "unlock_town_tier_for_wall_tier_3", 2))])
				return
			var next_cost := _get_wall_upgrade_cost(tier + 1, w_is_outer)
			coin["claimed"] = true
			_on_coin_paid(cx)
			w["coins"] = int(w["coins"]) + 1
			if int(w["coins"]) >= next_cost:
				w["coins"] = 0
				_begin_construction(w, "wall_tier_%d" % (tier + 1), tier + 1)
				add_banner("성벽 공사 시작 — 목수가 짓습니다 (%.1f초 · 목수 많을수록 단축 · 밤에는 중단)" % float(w["build_sec"]), 2.5)
			return

	# Upgrade tower — 결제 후 목수가 건축
	for t in towers:
		var ttier := int(t["tier"])
		if absf(float(t["x"]) - cx) <= 50.0 and ttier < 2:
			if bool(t.get("constructing", false)):
				_reject_coin_banner("망루 공사 중입니다 — 목수가 완성할 때까지 기다리세요")
				return
			if bool(t.get("field", false)) and not is_sector_unlocked_at(float(t["x"])):
				_reject_coin_banner("들판 망루: 본진 %d단계에 해금되는 구역입니다" % int(get_sector_at(float(t["x"])).get("unlock_town_tier", 2)), 2.5)
				return
			if not can_upgrade_tower_to(ttier + 1):
				if ttier + 1 == 2 and not has_quarry_tech:
					_reject_coin_banner("석탑 망루(Lv.2)는 채석장 기술이 필요합니다 — 채석장을 열어 석재 기술을 해금하세요")
				else:
					_reject_coin_banner("석탑 망루(Lv.2)는 본진 2단계가 필요합니다")
				return
			var tcost := int(balance.get_value("costs", "tower_tier_2", 4)) if ttier == 1 else int(balance.get_value("costs", "tower_tier_1", 3))
			coin["claimed"] = true
			_on_coin_paid(cx)
			t["coins"] = int(t["coins"]) + 1
			if int(t["coins"]) >= tcost:
				t["coins"] = 0
				_begin_construction(t, "tower_tier_%d" % (ttier + 1), ttier + 1)
				add_banner("%s 공사 시작 — 목수가 짓습니다 (%.1f초)" % ["목조 망루 Lv.1" if ttier + 1 == 1 else "석탑 망루 Lv.2", float(t["build_sec"])], 2.5)
			return

	# Build farm plot (논: 결제 후 목수가 건축)
	for fp in farm_plots:
		if not fp.get("built", false) and absf(float(fp["x"]) - cx) <= 50.0:
			if bool(fp.get("constructing", false)):
				_reject_coin_banner("논 공사 중입니다 — 목수가 완성할 때까지 기다리세요")
				return
			fp["coins"] = int(fp["coins"]) + 1
			coin["claimed"] = true
			_on_coin_paid(cx)
			if int(fp["coins"]) >= int(balance.get_value("costs", "farm_plot", 3)):
				fp["coins"] = 0
				_begin_construction(fp, "farm_plot", 0)
				add_banner("논 공사 시작 — 목수가 짓습니다 (%.1f초)" % float(fp["build_sec"]), 2.5)
			return

	# 숲 팻말 벌목 지시 — 엽전 1닢으로 소나무 1그루 주문 (목수가 작업)
	for f in forests:
		if not bool(f.get("gone", false)) and int(f.get("trees_left", 0)) > 0 and absf(float(f.get("sign_x", f["x"])) - cx) <= 55.0:
			var max_orders := int(balance.get_value("builder_work", "max_cut_orders", 2))
			if int(f.get("cut_orders", 0)) >= max_orders:
				_reject_coin_banner("%s: 벌목 주문이 밀려 있습니다 — 목수를 더 확보하세요 (대기 %d)" % [str(f["label"]), int(f["cut_orders"])], 2.5)
				return
			coin["claimed"] = true
			f["cut_orders"] = int(f.get("cut_orders", 0)) + 1
			_on_coin_paid(cx)
			add_banner("%s 벌목 지시 — 목수가 나무를 벱니다 (남은 소나무 %d그루 · 대기 %d)\n베면 엽전을 물고 돌아와 세자 앞에서 뱉습니다 · 모두 베면 %s 떠남!" % [str(f["label"]), int(f["trees_left"]), int(f["cut_orders"]), str(f.get("near_label", ""))], 3.0)
			return

	# 뇌물/미끼 — 빈 바닥에 던진 엽전 근처에 도깨비가 있으면 나무·보부상 지불보다 우선해 미끼로 쓴다
	if _try_bribe_with_coin(cx, coin):
		return

	# Sprint 18: 흩어진 나무 벌목 지정 — 비용 슬롯(얇은 나무 1 · 굵은 나무 2)을 채우면 목수가 베러 간다
	for t in trees:
		if str(t.get("group", "")) != "":
			continue
		if bool(t.get("alive", true)) and absf(float(t["x"]) - cx) <= 60.0:
			if int(t.get("cut_orders", 0)) > 0:
				_reject_coin_banner("벌목 대기 중인 나무입니다 — 목수가 곧 벱니다", 1.8)
				return
			var o_cost := int(t.get("order_cost", 1))
			coin["claimed"] = true
			_on_coin_paid(cx)
			t["order_coins"] = int(t.get("order_coins", 0)) + 1
			if int(t["order_coins"]) >= o_cost:
				t["cut_orders"] = 1
				add_banner("%s 벌목 지시 — 목수가 베러 갑니다 (%s · 베면 엽전 %d닢을 물고 돌아옴)" % [str(t.get("label", "들소나무")), "굵은 나무" if bool(t.get("thick", false)) else "얇은 나무", int(t.get("yield_coins", 1))], 2.8)
			else:
				add_banner("%s 벌목 비용 %d/%d엽전" % [str(t.get("label", "들소나무")), int(t["order_coins"]), o_cost], 1.8)
			return

	# Sprint 18: 벌목 터(빈 땅)에 논 건설 — 터에서 용도를 바꿔 짓는다
	for lot in cleared_lots:
		if bool(lot.get("built", false)) or bool(lot.get("constructing", false)):
			continue
		if absf(float(lot["x"]) - cx) <= 45.0:
			var lot_cost := int(balance.get_value("costs", "farm_plot", 3))
			coin["claimed"] = true
			_on_coin_paid(cx)
			lot["coins"] = int(lot.get("coins", 0)) + 1
			if int(lot["coins"]) >= lot_cost:
				lot["coins"] = 0
				lot["constructing"] = true
				lot["build_work"] = 0.0
				lot["build_sec"] = _construction_sec("cleared_farm")
				lot["build_key"] = "cleared_farm"
				lot["build_target"] = 0
				lot["assigned_builders"] = 0
				add_banner("벌목 터에 논 공사 시작 — 목수가 짓습니다 (%.1f초)" % float(lot["build_sec"]), 2.5)
			else:
				add_banner("벌목 터 논 건설 %d/%d엽전" % [int(lot["coins"]), lot_cost], 1.6)
			return

	# Sprint 18: 보부상 상시 NPC — 1엽전을 주면 멀리 다녀와 8엽전을 왕 앞에 뿌린다
	if not merchant.is_empty() and absf(float(merchant.get("x", 150.0)) - cx) <= float(balance.get_value("merchant", "interact_radius", 60.0)):
		coin["claimed"] = true
		_on_coin_paid(cx)
		_merchant_offer_coin()
		return

func can_buy_peddler_bundle() -> bool:
	if is_game_over or (is_victory and not post_victory_explore):
		return false
	if not get_peddler_active():
		return false
	if int(peddler.get("purchases_today", 0)) >= int(peddler.get("daily_limit", 3)):
		return false
	if float(peddler.get("cooldown_left", 0.0)) > 0.0:
		return false
	if king_coins < int(peddler.get("cost", 3)):
		return false
	return true


func open_peddler_bundle(forced_outcome_id: String = "", prepaid: bool = false) -> Dictionary:
	if prepaid:
		# 엽전 떨어뜨리기로 이미 3닢을 냈다: 한도·쿨다운만 확인
		if is_game_over:
			return {"ok": false, "reason": "game_over"}
		if int(peddler.get("purchases_today", 0)) >= int(peddler.get("daily_limit", 3)):
			return {"ok": false, "reason": "daily_limit"}
		if float(peddler.get("cooldown_left", 0.0)) > 0.0:
			return {"ok": false, "reason": "cooldown"}
	else:
		if not can_buy_peddler_bundle():
			return {"ok": false, "reason": "limit_cooldown_or_insufficient_coins"}
		king_coins -= int(peddler.get("cost", 3))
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
			_spawn_coin_burst(2, float(peddler["x"]) + 34.0, 60.0, "burst")
		"big_coins":
			_spawn_coin_burst(4, float(peddler["x"]) + 34.0, 70.0, "burst")
		"talisman":
			has_protection_talisman = true
		"jackpot_coins":
			_spawn_coin_burst(5, float(peddler["x"]) + 34.0, 80.0, "burst")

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
	_spawn_slot_fly(king_x, float(units[archer_idx]["x"]), cost)
	_spawn_slot_burst(float(units[archer_idx]["x"]), cost, cost)
	units[archer_idx]["job"] = Job.OFFICER
	units[archer_idx]["attack_timer"] = 0.0
	units[archer_idx]["max_hp"] = 0.0
	_ensure_officer_stats(units[archer_idx])
	units[archer_idx]["downed"] = false
	units[archer_idx]["revive_coins"] = 0
	units[archer_idx]["officer_mode"] = "idle"
	# Sprint 27: 활잡이 슬롯 반납 → 무관 슬롯은 다음 동기화에서 신규 배정
	units[archer_idx]["archer_slot_side"] = SLOT_UNASSIGNED
	units[archer_idx]["archer_slot_index"] = 0
	units[archer_idx]["archer_slot_x"] = 0.0
	units[archer_idx]["archer_slot_depth"] = 0.0
	units[archer_idx]["officer_slot_side"] = SLOT_UNASSIGNED
	units[archer_idx]["officer_slot_index"] = 0
	units[archer_idx]["officer_commit_side"] = 0
	units[archer_idx]["gate_slot"] = -1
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
	_reset_gate_march_state()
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
	# Sprint 14: 귀문 파괴 즉시 보복 웨이브 — 하늘 붉어짐 + 경고음 + 경고 배너 + 즉시 출현
	var rcfg: Dictionary = balance.get_value("wave_scaling", "retaliation", {})
	var base := int(rcfg.get("count_base", 3))
	var per_day := int(rcfg.get("count_per_day_after_2", 1))
	var cap := int(rcfg.get("count_cap", 8))
	var cnt := mini(cap, base + maxi(0, day - 2) * per_day)
	counter_wave_triggered_count += 1
	retaliation_timer = float(rcfg.get("sky_red_sec", 7.0))
	retaliation_side = side
	play_sfx("alert")
	var brute_from := int(rcfg.get("brute_from_day", 4))
	var thief_from := int(rcfg.get("thief_from_day", 5))
	for i in range(cnt):
		var vid := "normal"
		if i == 0 and day >= brute_from:
			vid = "brute"
		elif i % 3 == 1:
			vid = "swift"
		_spawn_dokkaebi(side, vid, "big")
		night_dokkaebi_spawned += 1
	if day >= thief_from:
		_spawn_dokkaebi(-side, "thief", "big")
		night_dokkaebi_spawned += 1
	_spawn_particles("fire", float(left_portal_x if side < 0 else right_portal_x), 16)
	# 다른 출현 배너에 묻히지 않게 보복 경고를 마지막에 세운다
	add_banner("귀문 파괴! 하늘이 붉어집니다 — 즉시 보복 웨이브 %d마리!" % cnt, 4.0)


func _mount_cfg(mount_id: String = "") -> Dictionary:
	var mounts_cfg: Dictionary = balance.data.get("mounts", {}) if balance.data.get("mounts", {}) is Dictionary else {}
	var mid := current_mount if mount_id == "" else mount_id
	var m: Variant = mounts_cfg.get(mid, {})
	return m if m is Dictionary else {}


func get_pouch_max() -> int:
	return pouch_capacity + mount_pouch_bonus


func _apply_mount_stats(mount_id: String) -> void:
	var m: Dictionary = _mount_cfg(mount_id)
	current_mount = mount_id
	king_speed = float(m.get("speed", 260.0))
	mount_pouch_bonus = int(m.get("pouch_bonus", 0))
	king_max_coins = get_pouch_max()
	mount_max_stamina = float(m.get("max_stamina", 100.0)) + float(mount_stamina_bonus)
	mount_stamina = mount_max_stamina
	mount_special_cd = 0.0


func switch_mount(mount_id: String) -> bool:
	if not _is_mount_unlocked(mount_id):
		return false
	if not _is_mount_discovered(mount_id):
		return false
	_apply_mount_stats(mount_id)
	if mount_id != "horse":
		add_banner("%s 탑승! 특수능력: %s" % [_mount_label(mount_id), str(_mount_cfg(mount_id).get("special", "특수능력"))], 2.5)
	return true


func get_mount_special_cooldown() -> float:
	return mount_special_cd


func use_mount_special() -> Dictionary:
	var m := _mount_cfg()
	var cost := float(m.get("skill_stamina_cost", 20.0))
	if mount_special_cd > 0.0:
		return {"ok": false, "reason": "cooldown", "cooldown": mount_special_cd}
	if mount_stamina < cost:
		return {"ok": false, "reason": "low_stamina"}
	mount_stamina -= cost
	mount_special_cd = float(m.get("skill_cd_sec", 4.0))
	mount_special_use_count += 1
	var sk_name := str(m.get("special", "특수능력"))
	if current_mount == "haetae":
		# 도깨비불: 어보도둑 추격 표시 강화 — 어보를 든 도깨비가 있으면 도주 속도를 늦춘다
		seal_track_timer = float(m.get("seal_track_sec", 4.0))
		var carrier := _find_seal_carrier()
		_spawn_particles("spark", king_x, 14)
		play_sfx("gong_dawn")
		if not carrier.is_empty():
			add_banner("도깨비불! 어보를 든 도깨비의 발이 묶입니다 — 추격하세요!", 2.5)
			return {"ok": true, "special": sk_name, "carrier": true}
		return {"ok": true, "special": sk_name, "carrier": false}
	if current_mount == "tiger":
		var rng2 := float(m.get("roar_range", 240.0))
		var hits2 := 0
		for i in range(dokkaebis.size() - 1, -1, -1):
			var e: Dictionary = dokkaebis[i]
			if absf(float(e["x"]) - king_x) <= rng2:
				hits2 += 1
				e["stagger_timer"] = maxf(float(e.get("stagger_timer", 0.0)), float(m.get("roar_stagger_sec", 2.0)))
				var pdir := signf(float(e["x"]) - king_x)
				if pdir == 0.0:
					pdir = 1.0
				e["x"] = clampf(float(e["x"]) + pdir * float(m.get("roar_push", 90.0)), world_min_x + 40.0, world_max_x - 40.0)
		_add_fx("cannon", king_x, king_x + 40.0, 0.35)
		_spawn_particles("dust", king_x, 14)
		play_sfx("cannon")
		return {"ok": true, "special": sk_name, "hits": hits2}
	if current_mount == "noru":
		var leap := float(m.get("leap_distance", 280.0))
		king_x = clampf(king_x + king_facing * leap, world_min_x + 40.0, world_max_x - 40.0)
		for e in dokkaebis:
			if absf(float(e["x"]) - king_x) <= 90.0:
				e["stagger_timer"] = maxf(float(e.get("stagger_timer", 0.0)), 0.5)
		_spawn_particles("dust", king_x, 10)
		return {"ok": true, "special": sk_name}
	if current_mount == "bull":
		var rng3 := float(m.get("skill_range", 220.0))
		var push := float(m.get("skill_push_distance", 140.0))
		var hits3 := 0
		var dir3 := signf(king_facing) if absf(king_facing) > 0.01 else 1.0
		for i in range(dokkaebis.size() - 1, -1, -1):
			var e2: Dictionary = dokkaebis[i]
			if bool(e2.get("flying", false)):
				continue
			if absf(float(e2["x"]) - king_x) <= rng3:
				hits3 += 1
				e2["x"] = clampf(float(e2["x"]) + dir3 * push, world_min_x + 40.0, world_max_x - 40.0)
				e2["stagger_timer"] = maxf(float(e2.get("stagger_timer", 0.0)), 0.6)
		_spawn_particles("dust", king_x + dir3 * 40.0, 12)
		play_sfx("hit")
		return {"ok": true, "special": sk_name, "hits": hits3}
	# 조랑말: 질주
	var dist0 := float(m.get("special_distance", 90.0))
	king_x = clampf(king_x + king_facing * dist0, world_min_x + 40.0, world_max_x - 40.0)
	return {"ok": true, "special": sk_name}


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
	var fm_cost := int(balance.get_value("fire_master", "cost", 8))
	king_coins -= fm_cost
	_spawn_slot_fly(king_x, float(balance.get_value("fire_master", "post_x", -230.0)), fm_cost)
	_spawn_slot_burst(float(balance.get_value("fire_master", "post_x", -230.0)), fm_cost, fm_cost)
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
					_apply_dokkaebi_damage(i, dmg, "fire")


func can_roll_dice() -> bool:
	if is_game_over or (is_victory and not post_victory_explore):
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
	_spawn_slot_fly(king_x, float(dice_board.get("x", 680.0)), cost)
	_spawn_slot_burst(float(dice_board.get("x", 680.0)), cost, cost)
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
	# Sprint 18: 주사위 상금도 바닥에 물리 엽전으로 떨어뜨린다
	if payout > 0:
		_spawn_coin_burst(payout, float(dice_board.get("x", 680.0)) + 30.0, 70.0, "burst")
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


func _get_wall_upgrade_cost(target_tier: int, outer: bool = false) -> int:
	# Sprint 21: 외성(영토 확장)은 별도 비용표(costs.outer_wall_tier_*)를 쓴다 — 해금 게이트(can_upgrade_wall_to)는 그대로
	var prefix := "outer_wall" if outer else "wall"
	match target_tier:
		1: return int(balance.get_value("costs", prefix + "_tier_1", 1))
		2: return int(balance.get_value("costs", prefix + "_tier_2", 3))
		3: return int(balance.get_value("costs", prefix + "_tier_3", 8))
	return 999


func get_pouch_used() -> int:
	var c_slots := int(balance.get_value("pouch", "coin_slots", 1))
	var j_slots := int(balance.get_value("pouch", "jade_slots", 3))
	return king_coins * c_slots + king_jades * j_slots


func get_pouch_free() -> int:
	return maxi(0, get_pouch_max() - get_pouch_used())


func get_coin_capacity() -> int:
	# Sprint 29 (27): 실제 소지 가능한 엽전 한도 — 옥 1개가 3칸을 차지하므로 그만큼 엽전 자리가 줄어든다
	var j_slots := maxi(1, int(balance.get_value("pouch", "jade_slots", 3)))
	return maxi(0, get_pouch_max() - king_jades * j_slots)


func is_pouch_full() -> bool:
	return get_pouch_free() <= 0


func has_coin_room() -> bool:
	# Sprint 34 Fix: 주머니에 엽전이 들어갈 빈 자리가 있는가 — 가득 차면(king_coins >= get_coin_capacity()) 엽전 자석이 멈춘다
	return king_coins < get_coin_capacity()


# =========================================================
# Sprint 24: 12) 엽전 주머니 UI — 평소 숨김 · 동전 입출 때 오른쪽 그래픽 출현
# =========================================================
func pouch_ui_trigger(reason: String, delta_coins: int = 0) -> void:
	var cfg: Dictionary = balance.data.get("pouch_ui", {}) if balance.data.get("pouch_ui", {}) is Dictionary else {}
	var drop_mode := reason == "drop"
	pouch_ui_reason = reason
	pouch_ui_timer = float(cfg.get("drop_linger_sec", 1.6)) if drop_mode else float(cfg.get("linger_sec", 2.4))
	pouch_ui_alpha = 1.0
	pouch_ui_slide = 0.0
	pouch_ui_last_coins = king_coins
	var n := 1 if drop_mode else mini(int(cfg.get("max_fx_coins", 6)), maxi(1, absi(delta_coins)))
	var life := float(cfg.get("flight_sec", 0.42))
	for i in range(n):
		pouch_coin_fx.append({
			"dir": "drop" if drop_mode else ("in" if delta_coins >= 0 else "out"),
			"age": -float(i) * 0.05,
			"life": life,
			"seed": float(i),
		})


func _update_pouch_ui(delta: float) -> void:
	var cfg: Dictionary = balance.data.get("pouch_ui", {}) if balance.data.get("pouch_ui", {}) is Dictionary else {}
	if pouch_ui_last_coins != king_coins:
		var dc := king_coins - pouch_ui_last_coins
		pouch_ui_trigger("gain" if dc > 0 else "spend", dc)
	for i in range(pouch_coin_fx.size() - 1, -1, -1):
		pouch_coin_fx[i]["age"] = float(pouch_coin_fx[i].get("age", 0.0)) + delta
		if float(pouch_coin_fx[i]["age"]) > float(pouch_coin_fx[i].get("life", 0.42)):
			pouch_coin_fx.remove_at(i)
	var dropping := drop_gesture_active or key_drop_held or drop_btn_held
	if dropping:
		pouch_ui_reason = "drop"
		pouch_ui_timer = maxf(pouch_ui_timer, float(cfg.get("drop_linger_sec", 1.6)))
	if pouch_ui_timer > 0.0:
		pouch_ui_timer = maxf(0.0, pouch_ui_timer - delta)
		pouch_ui_alpha = minf(1.0, pouch_ui_alpha + delta * 8.0)
	elif pouch_ui_alpha > 0.0:
		pouch_ui_alpha = maxf(0.0, pouch_ui_alpha - delta / maxf(0.05, float(cfg.get("fade_sec", 0.6))))
	if pouch_ui_alpha <= 0.0:
		pouch_ui_slide = minf(1.0, pouch_ui_slide + delta * 6.0)


func get_pouch_ui_state() -> Dictionary:
	var cfg: Dictionary = balance.data.get("pouch_ui", {}) if balance.data.get("pouch_ui", {}) is Dictionary else {}
	var fade := float(cfg.get("fade_sec", 0.6))
	var linger := float(cfg.get("linger_sec", 2.4))
	var drop_linger := float(cfg.get("drop_linger_sec", 1.6))
	var dropping := drop_gesture_active or key_drop_held or drop_btn_held
	var cur_linger := drop_linger if pouch_ui_reason == "drop" else linger
	var remain := (pouch_ui_timer + fade * pouch_ui_alpha) if pouch_ui_alpha > 0.0 else 0.0
	return {
		"visible": pouch_ui_alpha > 0.001,
		"alpha": pouch_ui_alpha,
		"reason": pouch_ui_reason,
		"timer": pouch_ui_timer,
		"linger_sec": cur_linger,
		"fade_sec": fade,
		"drop_active": dropping,
		"hide_in_sec": remain,
		"total_visible_sec": cur_linger + fade,
		"fx_count": pouch_coin_fx.size(),
		"always_show_jade_panel": bool(cfg.get("always_show_jade_panel", true)),
	}


func add_yeopjeon(amount: int) -> int:
	if amount <= 0:
		return 0
	var free := get_pouch_free()
	var added := mini(amount, free)
	king_coins += added
	if added > 0:
		pouch_ui_trigger("gain", added)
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
	king_max_coins = get_pouch_max()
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
		# Sprint 18: 물리 엽전 — 튕김 속도(vx) 감쇠로 굴러가고, 공중 높이(h)가 낙하한다
		var vx := float(c.get("vx", 0.0))
		if absf(vx) > 1.0:
			c["x"] = clampf(float(c["x"]) + vx * delta, world_min_x + 20.0, world_max_x - 20.0)
			c["vx"] = vx * maxf(0.0, 1.0 - delta * 4.2)
		if float(c.get("h", 0.0)) > 0.0:
			c["h"] = maxf(0.0, float(c["h"]) - delta * 90.0)
		# Sprint 18: 비용 슬롯 지불·미끼는 세자가 직접 떨어뜨린 엽전(bait)만 쓴다.
		# 주민이 뱉은 엽전·보상·피격 드랍(burst/hit)은 바닥에 떨어져 세자가 주워 담을 때만 주머니로 들어간다.
		if str(c.get("kind", "bait")) == "bait" and not c.get("claimed", false):
			_resolve_coin_interaction(i)
		if c.get("claimed", false):
			dropped_coins.remove_at(i)
			continue
		# Sprint 29 (27): 보상·드랍 엽전 자석 — 세자 110px 안의 비-미끼 엽전은 세자 쪽으로 끌려온다
		# (미끼=bait 제외: 직접 떨어뜨린 지불·뇌물 엽전은 제자리에 있어야 한다)
		# Sprint 34 Fix: 주머니가 가득 차면(빈 자리 0) 자석도 멈춰 엽전이 그 자리에 그대로 남는다
		var dcx := float(c["x"])
		if has_coin_room() and str(c.get("kind", "burst")) != "bait" and not c.get("claimed", false):
			var magnet_r := float(balance.get_value("king", "coin_magnet_radius", 110.0))
			var dxk := king_x - dcx
			if absf(dxk) <= magnet_r and absf(dxk) > 0.5:
				var mstep := float(balance.get_value("king", "coin_magnet_speed", 320.0)) * delta
				c["x"] = clampf(dcx + signf(dxk) * minf(absf(dxk), mstep), world_min_x + 20.0, world_max_x - 20.0)
		var eff_pickup_r := pickup_r
		if current_mount == "horse" and king_moving:
			eff_pickup_r += float(_mount_cfg("horse").get("magnet_radius", 150.0))
		if float(c["age"]) > 1.5 and absf(float(c["x"]) - king_x) <= eff_pickup_r:
			# 주머니가 가득 차면 엽전은 바닥에 그대로 남는다 (물가 손실 없음 — 바닥 드롭)
			if add_yeopjeon(1) > 0:
				play_sfx("coin")
				dropped_coins.remove_at(i)
			elif pouch_full_notice_cd <= 0.0:
				# Sprint 29 (27): 왜 안 주워지는지 보이지 않던 문제 — 가득 참을 짧게 알린다
				pouch_full_notice_cd = 2.5
				add_banner("주머니가 가득 찼습니다 — 엽전은 바닥에 남습니다 (옥 %d개가 %d칸 사용)" % [king_jades, king_jades * int(balance.get_value("pouch", "jade_slots", 3))], 2.0)


func _update_dropped_jades(delta: float) -> void:
	var pickup_r := float(balance.get_value("king", "coin_pickup_radius", 44.0))
	var js := maxi(1, int(balance.get_value("pouch", "jade_slots", 3)))
	for i in range(dropped_jades.size() - 1, -1, -1):
		var j: Dictionary = dropped_jades[i]
		j["age"] = float(j.get("age", 0.0)) + delta
		if bool(j.get("claimed", false)):
			continue
		if float(j["age"]) > 1.5 and absf(king_x - float(j["x"])) <= pickup_r and get_pouch_free() >= js:
			king_jades += 1
			j["claimed"] = true
			jade_recovered_total += 1
			if j.get("from_thief", false):
				jade_stolen_total = maxi(0, jade_stolen_total - 1)
			add_banner("떨어진 옥을 되찾았습니다 (소지 옥 %d)" % king_jades, 1.8)
			play_sfx("coin")
			continue
		# 밤에 지상 도깨비가 가까이 오면 옥을 줏어 달아난다 (처치하면 되찾음)
		if phase == Phase.NIGHT:
			for e in dokkaebis:
				if bool(e.get("bribed", false)) or bool(e.get("flying", false)) or str(e.get("variant", "")) == "thief":
					continue
				if absf(float(e["x"]) - float(j["x"])) <= 26.0:
					j["claimed"] = true
					e["carrying_jade"] = true
					e["bribed"] = true
					e["bribe_state"] = "retreat"
					e["bribe_x"] = float(e["x"])
					e["retreat_timer"] = 40.0
					jade_stolen_total += 1
					add_banner("도깨비가 떨어진 옥을 줏어 달아납니다! 잡으면 되찾습니다", 2.5)
					break
	for i in range(dropped_jades.size() - 1, -1, -1):
		if bool(dropped_jades[i].get("claimed", false)):
			dropped_jades.remove_at(i)


func _enforce_hunting_ground_caps() -> void:
	for zi in range(hunting_grounds.size()):
		var hg: Dictionary = hunting_grounds[zi]
		var cap := get_hunting_ground_capacity(zi)
		var inside: Array = []
		for i in range(wildlife.size()):
			if absf(float(wildlife[i]["x"]) - float(hg["x"])) <= float(hg["radius"]):
				inside.append(i)
		while inside.size() > cap:
			var rm_i := int(inside.pop_back())
			_spawn_particles("spark", float(wildlife[rm_i]["x"]), 4)
			wildlife.remove_at(rm_i)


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
		"zone": "hunting",
		"flee_timer": 0.0,
		"flee_dir": 1.0,
		"flee_cd": 0.0,
	})


func _update_exploration_ambushes() -> void:
	var trig := float(balance.get_value("exploration_events", "trigger_radius", 130.0))
	for ev in exploration_events:
		if str(ev.get("kind", "")) != "ambush" or bool(ev.get("triggered", false)) or bool(ev.get("completed", false)):
			continue
		if absf(king_x - float(ev.get("x", 0.0))) <= trig:
			_trigger_exploration_ambush(ev)


func _update_wildlife(delta: float) -> void:
	if phase == Phase.DAY or phase == Phase.DUSK_WARNING:
		wildlife_respawn_timer -= delta
		if wildlife_respawn_timer <= 0.0:
			if hunting_grounds.is_empty():
				wildlife_respawn_timer = get_wildlife_respawn_interval()
				if wildlife.size() < 4:
					var kind0 := "deer" if (wildlife.size() % 2 == 1) else "rabbit"
					var x_pos0 := -460.0 if wildlife.size() % 2 == 0 else 480.0
					_spawn_wildlife(kind0, x_pos0)
			else:
				# Sprint 14: 사냥터별 수용량(건물을 세우면 줄어듦) — 남은 사냥터에만 리스폰
				var best_zone := -1
				var best_free := 0
				for zi in range(hunting_grounds.size()):
					var hg: Dictionary = hunting_grounds[zi]
					var inside := 0
					for w in wildlife:
						if absf(float(w["x"]) - float(hg["x"])) <= float(hg["radius"]):
							inside += 1
					var free := get_hunting_ground_capacity(zi) - inside
					if free > best_free:
						best_free = free
						best_zone = zi
				if best_zone != -1:
					var hg2: Dictionary = hunting_grounds[best_zone]
					var kind := "deer" if (total_wildlife_hunted + wildlife.size()) % 2 == 1 else "rabbit"
					var offset := float(((wildlife.size() * 53) % 120) - 60)
					_spawn_wildlife(kind, clampf(float(hg2["x"]) + offset, world_min_x + 120.0, world_max_x - 120.0))
					wildlife_respawn_timer = get_wildlife_respawn_interval() / get_hunting_efficiency_mult(best_zone)
				else:
					wildlife_respawn_timer = 2.0
				# Sprint 14 seq 80: 건물로 사냥터 수용량이 줄면 초과 야생동물은 떠난다 (사슴·토끼 감소)
				_enforce_hunting_ground_caps()
		# Sprint 17: 모닥불 근처 사냥감 — 동시 개체 수 상한(max_alive)과 일정 간격 리스폰
		var cf_max := get_campfire_max_alive()
		var cf_count := get_campfire_wildlife_count()
		if cf_count > cf_max:
			for ri in range(wildlife.size() - 1, -1, -1):
				if cf_count <= cf_max:
					break
				if str(wildlife[ri].get("zone", "")) == "campfire":
					wildlife.remove_at(ri)
					cf_count -= 1
		campfire_wildlife_timer -= delta
		if campfire_wildlife_timer <= 0.0:
			if cf_count < cf_max:
				_spawn_campfire_wildlife()
				campfire_wildlife_timer = get_campfire_respawn_interval()
			else:
				# 상한에 등어 있을 때는 다음 빈자리까지 대기 — 리스폰 간기는 최소 respawn_sec 유지
				campfire_wildlife_timer = 0.0

	# 사냥감 이동 + 도망 움직임 (Sprint 17: 세자·궁수·무관이 가까이 오면 반대 방향으로 빠르게 도망)
	var cf_cfg := campfire_wildlife_cfg
	var cf_x := float(cf_cfg.get("x", 0.0))
	var cf_rad := float(cf_cfg.get("radius", 380.0))
	var flee_radius := float(cf_cfg.get("flee_radius", 160.0))
	var flee_mult := float(cf_cfg.get("flee_speed_mult", 2.0))
	var flee_dur := float(cf_cfg.get("flee_duration_sec", 1.4))
	var cf_wander := float(cf_cfg.get("wander_radius", 90.0))
	for w in wildlife:
		var wx := float(w["x"])
		var is_cf := str(w.get("zone", "")) == "campfire"
		var has_threat := false
		var threat_x := 0.0
		var best_d := flee_radius
		if absf(king_x - wx) < best_d:
			best_d = absf(king_x - wx)
			threat_x = king_x
			has_threat = true
		for u in units:
			var uj := int(u["job"])
			if uj == Job.ARCHER or uj == Job.OFFICER:
				var dd := absf(float(u["x"]) - wx)
				if dd < best_d:
					best_d = dd
					threat_x = float(u["x"])
					has_threat = true
		if float(w.get("flee_cd", 0.0)) > 0.0:
			w["flee_cd"] = maxf(0.0, float(w["flee_cd"]) - delta)
		if has_threat and float(w.get("flee_timer", 0.0)) <= 0.0 and float(w.get("flee_cd", 0.0)) <= 0.0:
			w["flee_timer"] = flee_dur
			var away := signf(wx - threat_x)
			if away == 0.0:
				away = 1.0
			w["flee_dir"] = away
			w["flee_cd"] = 0.8
		if float(w.get("flee_timer", 0.0)) > 0.0:
			w["flee_timer"] = maxf(0.0, float(w["flee_timer"]) - delta)
			var nfx := wx + float(w["flee_dir"]) * float(w["speed"]) * flee_mult * delta
			if is_cf:
				var lim := cf_rad * 0.85
				if nfx > cf_x + lim:
					nfx = cf_x + lim
					w["flee_dir"] = -1.0
				elif nfx < cf_x - lim:
					nfx = cf_x - lim
					w["flee_dir"] = 1.0
			else:
				if nfx > float(w["home_x"]) + cf_wander:
					nfx = float(w["home_x"]) + cf_wander
					w["flee_dir"] = -1.0
				elif nfx < float(w["home_x"]) - cf_wander:
					nfx = float(w["home_x"]) - cf_wander
					w["flee_dir"] = 1.0
			w["x"] = clampf(nfx, world_min_x + 120.0, world_max_x - 120.0)
			continue
		var nx := float(w["x"]) + float(w["dir"]) * float(w["speed"]) * delta
		var wr := cf_wander if is_cf else 90.0
		if absf(nx - float(w["home_x"])) > wr:
			w["dir"] = -float(w["dir"])
		w["x"] = clampf(nx, world_min_x + 120.0, world_max_x - 120.0)


func _find_damaged_wall() -> int:
	var best := -1
	var best_ratio := 1.0
	for i in range(walls.size()):
		if int(walls[i]["tier"]) > 0 and float(walls[i]["hp"]) < float(walls[i]["max_hp"]):
			var ratio := float(walls[i]["hp"]) / maxf(1.0, float(walls[i]["max_hp"]))
			if ratio < best_ratio:
				best_ratio = ratio
				best = i
	return best


func _inner_wall_x_for_side(side: float) -> float:
	# 안쪽(기본) 성벽 — 활잡이 기본 방어선
	for w in walls:
		if not bool(w.get("outer", false)) and signf(float(w["x"])) == signf(side):
			return float(w["x"])
	return side * 1012.0


func _wall_x_for_side(side: float) -> float:
	# Sprint 21: 영토 경계 = 그 방향에서 가장 바깥에 세워진 성벽 (외성 확장 시 영토가 넓어진다)
	var tb := get_territory_bounds()
	return tb.x if side < 0.0 else tb.y


func get_territory_bounds() -> Vector2:
	# 영토 = 안쪽 성벽 사이에서 시작해, 세워진(tier>0) 외성까지 확장된 구간
	var lo := _inner_wall_x_for_side(-1.0)
	var hi := _inner_wall_x_for_side(1.0)
	for w in walls:
		if int(w.get("tier", 0)) <= 0:
			continue
		var wx := float(w["x"])
		if wx < lo:
			lo = wx
		elif wx > hi:
			hi = wx
	return Vector2(minf(lo, hi), maxf(lo, hi))


func is_in_territory(x: float) -> bool:
	var tb := get_territory_bounds()
	return x >= tb.x and x <= tb.y


func get_wall_by_id(wid: String) -> Dictionary:
	for w in walls:
		if str(w.get("id", "")) == wid:
			return w
	return {}


func is_outer_wall_unlocked(w: Dictionary) -> bool:
	# 외성 해금 게이트: ① 그 방향 큰 귀문 봉인 ② (2단계부터) 앞 단계 외성 건설
	if not bool(w.get("outer", false)):
		return true
	if bool(w.get("requires_portal", true)):
		var side := int(w.get("side", 1))
		var idx := 0 if side < 0 else 1
		if not (idx < portals.size() and bool(portals[idx].get("destroyed", false))):
			return false
	var prev_id := str(w.get("requires_wall", ""))
	if prev_id != "":
		var prev := get_wall_by_id(prev_id)
		if prev.is_empty() or int(prev.get("tier", 0)) <= 0:
			return false
	return true


func get_outer_wall_lock_reason(w: Dictionary) -> String:
	var side_txt := "왼쪽" if int(w.get("side", 1)) < 0 else "오른쪽"
	if bool(w.get("requires_portal", true)):
		var idx := 0 if int(w.get("side", 1)) < 0 else 1
		if not (idx < portals.size() and bool(portals[idx].get("destroyed", false))):
			return "%s 큰 귀문을 먼저 봉인하세요" % side_txt
	var prev_id := str(w.get("requires_wall", ""))
	if prev_id != "":
		var prev := get_wall_by_id(prev_id)
		if prev.is_empty() or int(prev.get("tier", 0)) <= 0:
			return "%s 외성 %d단계를 먼저 세우세요" % [side_txt, int(prev.get("stage", 1))]
	return ""


func _update_towers(delta: float) -> void:
	var dmg_arr: Array = balance.get_value("towers", "damage_by_tier", [0, 1.0, 1.6])
	var rng_arr: Array = balance.get_value("towers", "range_by_tier", [0, 280.0, 330.0])
	var cd_arr: Array = balance.get_value("towers", "cooldown_by_tier", [0, 1.4, 1.1])
	for t in towers:
		var tier := int(t["tier"])
		if float(t.get("disrupted_timer", 0.0)) > 0.0:
			t["disrupted_timer"] = maxf(0.0, float(t["disrupted_timer"]) - delta)
			continue
		if tier <= 0:
			continue
		var idx := clampi(tier, 0, dmg_arr.size() - 1)
		var tx := float(t["x"])
		t["attack_timer"] = maxf(0.0, float(t.get("attack_timer", 0.0)) - delta)
		# Sprint 14: 지붕 망루(Lv.2)만 날도깨비(비행)를 격추할 수 있다
		var e_idx := _find_closest_dokkaebi(tx, float(rng_arr[idx]), tier >= 2)
		if e_idx != -1 and float(t["attack_timer"]) <= 0.0:
			t["attack_timer"] = float(cd_arr[idx]) * get_unit_cooldown_mult()
			var target_x := float(dokkaebis[e_idx]["x"])
			var vid := str(dokkaebis[e_idx].get("variant", "normal"))
			_add_fx("arrow", tx, target_x, 0.22)
			play_sfx("bow")
			if _apply_dokkaebi_damage(e_idx, float(dmg_arr[idx]) * get_unit_damage_mult(), "tower"):
				_spawn_particles("hit", target_x, 5)
			elif vid == "flyer":
				_spawn_particles("hit", target_x, 2)


func _update_outposts(delta: float) -> void:
	# Sprint 14: 외곽 전초기지 — 밤마다 들판을 지키는 전초 망루(비행 포함 사격)
	for op in outposts:
		if not op.get("built", false):
			continue
		op["attack_timer"] = maxf(0.0, float(op.get("attack_timer", 0.0)) - delta)
		if phase != Phase.NIGHT:
			continue
		var ox := float(op["x"])
		var e_idx := _find_closest_dokkaebi(ox, float(op.get("range", 320.0)), true)
		if e_idx != -1 and float(op["attack_timer"]) <= 0.0:
			op["attack_timer"] = float(op.get("cooldown_sec", 1.3)) * get_unit_cooldown_mult()
			var tx := float(dokkaebis[e_idx]["x"])
			_add_fx("arrow", ox, tx, 0.24)
			play_sfx("bow")
			if _apply_dokkaebi_damage(e_idx, float(op.get("damage", 1.4)) * get_unit_damage_mult(), "tower"):
				_spawn_particles("hit", tx, 5)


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
		# Sprint 14: 화차/신기전은 불 — 거대 도깨비 추가 피해+경직, 날도깨비에는 약함
		for i in range(dokkaebis.size() - 1, -1, -1):
			if absf(float(dokkaebis[i]["x"]) - target_x) <= radius:
				_apply_dokkaebi_damage(i, dmg, "fire")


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
			"jade":
				col = Color(0.42, 0.96, 0.72) if i % 2 == 0 else Color(0.82, 1.0, 0.92)
				spd = 30.0 + float((i * 9) % 26)
				life = 0.7
				size = 3.2
			"dust":
				col = Color(0.76, 0.66, 0.50) if i % 2 == 0 else Color(0.62, 0.52, 0.38)
				spd = 24.0 + float((i * 15) % 34)
				life = 0.9
				size = 5.5
			"rock":
				col = Color(0.54, 0.50, 0.44) if i % 2 == 0 else Color(0.40, 0.36, 0.32)
				spd = 54.0 + float((i * 21) % 44)
				life = 0.75
				size = 4.5
			"cloud":
				col = Color(0.82, 0.86, 0.92) if i % 2 == 0 else Color(0.66, 0.72, 0.82)
				spd = 18.0 + float((i * 11) % 30)
				life = 1.0
				size = 7.0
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
	for i in range(float_texts.size() - 1, -1, -1):
		float_texts[i]["age"] = float(float_texts[i].get("age", 0.0)) + delta
		if float(float_texts[i]["age"]) >= float(float_texts[i].get("life", 1.6)):
			float_texts.remove_at(i)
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
		var cost := get_effective_tool_cost(int(shop["cost"]))
		while int(shop["stock"]) >= cost:
			var peasant_idx := _find_closest_unit(float(shop["x"]), Job.PEASANT)
			if peasant_idx == -1:
				break
			shop["stock"] = int(shop["stock"]) - cost
			units[peasant_idx]["job"] = int(shop["job"])
			units[peasant_idx]["work_timer"] = 2.0
			# Sprint 27: 직업이 바뀌면 이전 직업의 방어선 슬롯을 해제 (신규 배정 대상)
			units[peasant_idx]["archer_slot_side"] = SLOT_UNASSIGNED
			units[peasant_idx]["archer_slot_index"] = 0
			units[peasant_idx]["archer_slot_x"] = 0.0
			units[peasant_idx]["archer_slot_depth"] = 0.0
			units[peasant_idx]["officer_slot_side"] = SLOT_UNASSIGNED
			units[peasant_idx]["officer_slot_index"] = 0
			units[peasant_idx]["officer_commit_side"] = 0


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


func _is_wall_between_x(x_from: float, x_to: float) -> bool:
	# Sprint 26 (19·21번): 서 있는 성벽이 두 지점 사이를 막고 있는지 — 성벽 너머로는 돌진할 수 없다
	for w in walls:
		if int(w.get("tier", 0)) <= 0 or float(w.get("hp", 0.0)) <= 0.0:
			continue
		var wx := float(w["x"])
		if (x_from - wx) * (x_to - wx) < 0.0:
			return true
	return false


func _find_closest_wildlife(x_pos: float, max_dist: float) -> int:
	var best_idx := -1
	var best_d := max_dist
	for i in range(wildlife.size()):
		var d := absf(float(wildlife[i]["x"]) - x_pos)
		if d <= best_d:
			best_d = d
			best_idx = i
	return best_idx


func _inner_wall_dict_for_side(side: float) -> Dictionary:
	# Sprint 26: 안쪽(기본) 성벽 딕셔너리 — 무관 야간 전투 기준
	for w in walls:
		if not bool(w.get("outer", false)) and signf(float(w["x"])) == signf(side):
			return w
	return {}


func get_wall_inside_x(wall: Dictionary) -> float:
	# Sprint 26 (18번): 성벽 복구 위치 = 성벽선에서 성 안쪽으로 repair_inside_offset(72px)
	var wx := float(wall.get("x", 0.0))
	var side := signf(float(wall.get("side", -1 if wx < 0.0 else 1)))
	var off := float(balance.get_value("wall_defense", "repair_inside_offset", 72.0))
	return wx - side * off


func _step_inside_wall_x(ux: float, target_x: float, wx: float, side: float, step: float) -> float:
	# Sprint 26 (18번): 성벽 안쪽 유지 이동 — 안쪽선(target_x)보다 벽 쪽으로 나가지 않고,
	# 벽 밖에 있던 유닛은 벽선(wx)을 넘는 순간 안쪽선으로 들어선다 (노출 구간 최소화)
	var nx := move_toward(ux, target_x, step)
	if side < 0.0:
		if ux >= target_x:
			nx = maxf(nx, target_x)
		elif nx > wx - 1.0:
			nx = target_x
	else:
		if ux <= target_x:
			nx = minf(nx, target_x)
		elif nx < wx + 1.0:
			nx = target_x
	return nx


# =========================================================
# Sprint 27 (22·23번): 방어선 슬롯 고정 시스템 (활잡이·무관)
#  - 슬롯 상태: 유닛 dict의 archer_slot_side/index/x · officer_slot_side/index (+ officer_commit_side)
#  - side: -1=서쪽 성벽, +1=동쪽 성벽, 0=중앙(1명뿐일 때)
#  - 배정 규칙: 1명=중앙(0) · 2명 이상=서쪽 ceil(n/2) · 동쪽 floor(n/2) (차이 ≤ 1, 홀수면 서쪽 +1)
#  - 최소 이동 재균형: 이미 유효한 슬롯은 유지, 빠진 인원만 빈 슬롯으로 이동
#  - 야간(NIGHT)·해질녘(DUSK_WARNING): 기존 배정 고정, 미배정(신규 고용·전직)만 빈 슬롯에 배정
#  - 전면 재균형은 안전한 시점(낮에 적 없음 · 새벽 정산 · _enter_night 직후 웨이브 시작 전)에만
# =========================================================

func _archer_slot_side_targets(n: int) -> Vector2i:
	if n <= 1:
		return Vector2i(0, 0)
	return Vector2i((n + 1) / 2, n / 2)


func get_archer_slot_depth(index: int) -> float:
	# Sprint 34 Fix: 활잡이 대열 깊이(y) 오프셋 — 슬롯 번호별 고정값(야간 고정 유지, 렌덤 없음)
	var arr: Array = balance.get_value("squad", "archer_defense_slot_depth", [0.0, 2.0, 1.0, 3.0, 1.5, 2.5])
	if arr.is_empty():
		return 0.0
	return float(arr[index % arr.size()])


func get_archer_slot_x(side: int, index: int) -> float:
	if side == 0:
		return 0.0
	var off := float(balance.get_value("squad", "archer_defense_offset", 70.0))
	var spacing := float(balance.get_value("squad", "archer_defense_slot_spacing", 21.0))
	# Sprint 34 Fix: 슬롯별 소폭 불규칙 오프셋 — 등거리 일렬 대신 살짝 겹치는 자연스러운 대열 (동·서 거울 대칭 유지)
	var jit := 0.0
	var jit_arr: Array = balance.get_value("squad", "archer_defense_slot_jitter", [])
	if jit_arr is Array and jit_arr.size() > 0:
		jit = float(jit_arr[index % jit_arr.size()])
	return _inner_wall_x_for_side(float(side)) - float(side) * (off + float(index) * spacing + jit)


func _archer_slot_valid(u: Dictionary, wt: int, et: int) -> bool:
	var side := int(u.get("archer_slot_side", SLOT_UNASSIGNED))
	var idx := int(u.get("archer_slot_index", 0))
	if side != -1 and side != 1:
		return false
	if idx < 0:
		return false
	return idx < wt if side < 0 else idx < et


func _set_archer_slot(u: Dictionary, side: int, index: int) -> void:
	u["archer_slot_side"] = side
	u["archer_slot_index"] = index
	u["archer_slot_x"] = get_archer_slot_x(side, index)
	u["archer_slot_depth"] = get_archer_slot_depth(index) if side != 0 else 0.0


func _count_live_threats() -> int:
	# Sprint 27: 지금 필드에 살아 있는 위협(수비 도깨비·회유·도망 제외) 수 — 재균형 안전 판정용
	var c := 0
	for e in dokkaebis:
		if str(e.get("role", "")) == "gate_guard":
			continue
		if bool(e.get("bribed", false)) or bool(e.get("fleeing", false)):
			continue
		if float(e.get("hp", 0.0)) <= 0.0:
			continue
		c += 1
	return c


func rebalance_archer_slots() -> void:
	# Sprint 27 (22번): 안전 시점 전면 재균형 — 최소 이동(기존 슬롯 유지, 부족한 쪽만 이동)
	var arcs: Array = []
	for ui in range(units.size()):
		if int(units[ui]["job"]) == Job.ARCHER:
			arcs.append(ui)
	var n := arcs.size()
	if n == 0:
		return
	if n == 1:
		_set_archer_slot(units[int(arcs[0])], 0, 0)
		return
	var tg := _archer_slot_side_targets(n)
	var wt := tg.x
	var et := tg.y
	var kept: Dictionary = {}
	var pool: Array = []
	for ui in arcs:
		var u: Dictionary = units[ui]
		if _archer_slot_valid(u, wt, et):
			var key := "%d:%d" % [int(u["archer_slot_side"]), int(u["archer_slot_index"])]
			if not kept.has(key):
				kept[key] = ui
				continue
		pool.append(ui)
	if pool.is_empty():
		return
	var needed: Array = []
	for idx in range(wt):
		if not kept.has("-1:%d" % idx):
			needed.append({"side": -1, "index": idx})
	for idx in range(et):
		if not kept.has("1:%d" % idx):
			needed.append({"side": 1, "index": idx})
	if kept.is_empty():
		# 전원 미배정(신규 편성): 유닛 순서대로 서0·동0·서1·동1… 교대 배정 (Sprint 26 17번 규칙과 동일)
		var order: Array = []
		for r in range(n):
			var side := -1 if r % 2 == 0 else 1
			order.append({"side": side, "index": r / 2})
		for pi in range(pool.size()):
			_set_archer_slot(units[int(pool[pi])], int(order[pi]["side"]), int(order[pi]["index"]))
		return
	# 부분 재배치: 빠진 유닛을 현재 위치에서 가장 가까운 빈 슬롯에 (유닛 순서대로 greedy)
	for ui in pool:
		var ux := float(units[int(ui)]["x"])
		var best_i := 0
		var best_d := INF
		for ni in range(needed.size()):
			var sx := get_archer_slot_x(int(needed[ni]["side"]), int(needed[ni]["index"]))
			var d := absf(sx - ux)
			if d < best_d:
				best_d = d
				best_i = ni
		var pick: Dictionary = needed[best_i]
		needed.remove_at(best_i)
		_set_archer_slot(units[int(ui)], int(pick["side"]), int(pick["index"]))


func assign_missing_archer_slots() -> void:
	# Sprint 27 (22번): 야간·해질녘(고정 시간) — 기존 배정 유지, 미배정(신규 고용·복귀)만 빈 슬롯에 배정
	var arcs: Array = []
	for ui in range(units.size()):
		if int(units[ui]["job"]) == Job.ARCHER:
			arcs.append(ui)
	var n := arcs.size()
	if n == 0:
		return
	if n == 1:
		var u_only: Dictionary = units[int(arcs[0])]
		if int(u_only.get("archer_slot_side", SLOT_UNASSIGNED)) == SLOT_UNASSIGNED:
			_set_archer_slot(u_only, 0, 0)
		return
	var pool: Array = []
	for ui in arcs:
		var side := int(units[ui].get("archer_slot_side", SLOT_UNASSIGNED))
		if side == SLOT_UNASSIGNED or side == 0:
			pool.append(ui)
	if pool.is_empty():
		return
	var used_w: Dictionary = {}
	var used_e: Dictionary = {}
	for ui in arcs:
		var side2 := int(units[ui].get("archer_slot_side", SLOT_UNASSIGNED))
		if side2 == SLOT_UNASSIGNED or side2 == 0:
			continue
		var idx2 := int(units[ui].get("archer_slot_index", 0))
		if side2 < 0:
			used_w[idx2] = true
		else:
			used_e[idx2] = true
	for ui in pool:
		# 인원이 적은 쪽(동률이면 서쪽)의 가장 안쪽 빈 번호로
		var side3 := -1 if used_w.size() <= used_e.size() else 1
		var used: Dictionary = used_w if side3 < 0 else used_e
		var idx3 := 0
		while used.has(idx3):
			idx3 += 1
		used[idx3] = true
		_set_archer_slot(units[int(ui)], side3, idx3)


func _sync_archer_slots() -> void:
	# Sprint 27 (22번): 프레임마다 호출 — 안전 시점(낮에 적 없음·새벽)에만 전면 재균형, 그 외에는 미배정만
	if phase == Phase.DAY or phase == Phase.DAWN_SUMMARY:
		if _count_live_threats() == 0:
			rebalance_archer_slots()
		else:
			assign_missing_archer_slots()
	else:
		# 해질녘·밤: 전투 중 재배치 금지 — 기존 슬롯 고정, 신규/미배정만 빈 슬롯에
		assign_missing_archer_slots()


func get_archer_defense_plan(excluded_unit_indices: Array = []) -> Dictionary:
	# Sprint 26 (17번) 궁수 동·서 방어선 균등 분배 + Sprint 27 (22번) 슬롯 고정
	#  - 배정된 슬롯(archer_slot_side/index)이 있으면 그 슬롯을 그대로 보고한다 (야간 고정)
	#  - 아직 배정 전(게임 시작 직후·테스트)이면 17번 규칙(짝수 순번=서·홀수=동, 1명은 중앙)으로 계산
	var archer_ids: Array = []
	for ui in range(units.size()):
		if int(units[ui]["job"]) != Job.ARCHER:
			continue
		if excluded_unit_indices.has(ui):
			continue
		archer_ids.append(ui)
	var off := float(balance.get_value("squad", "archer_defense_offset", 70.0))
	var spacing := float(balance.get_value("squad", "archer_defense_slot_spacing", 26.0))
	var use_assigned := archer_ids.size() > 0
	for ui in archer_ids:
		var s := int(units[ui].get("archer_slot_side", SLOT_UNASSIGNED))
		if s == SLOT_UNASSIGNED:
			use_assigned = false
			break
		if archer_ids.size() >= 2 and s == 0:
			use_assigned = false
			break
	if use_assigned:
		var entries_a: Array = []
		var west_a := 0
		var east_a := 0
		var center_a := 0
		for ui in archer_ids:
			var ua: Dictionary = units[ui]
			var sa := int(ua["archer_slot_side"])
			var ia := int(ua.get("archer_slot_index", 0))
			var xa := get_archer_slot_x(sa, ia)
			entries_a.append({"unit_idx": ui, "side": sa, "slot_index": ia, "x": xa})
			if sa < 0:
				west_a += 1
			elif sa > 0:
				east_a += 1
			else:
				center_a += 1
		return {"total": archer_ids.size(), "west": west_a, "east": east_a, "center": center_a, "entries": entries_a}
	var entries: Array = []
	var west := 0
	var east := 0
	var center := 0
	for rank in range(archer_ids.size()):
		var ui2 := int(archer_ids[rank])
		if archer_ids.size() == 1:
			entries.append({"unit_idx": ui2, "side": 0, "x": 0.0})
			center += 1
			continue
		var side := -1.0 if rank % 2 == 0 else 1.0
		var slot := rank / 2
		var x := get_archer_slot_x(int(side), slot)
		entries.append({"unit_idx": ui2, "side": int(side), "x": x})
		if side < 0.0:
			west += 1
		else:
			east += 1
	return {"total": archer_ids.size(), "west": west, "east": east, "center": center, "entries": entries}


func _archer_move_to_defense_slot(u: Dictionary, ui: int, delta: float, speed: float, slots: Dictionary) -> void:
	if not slots.has(ui):
		return
	var x_t := float((slots[ui] as Dictionary)["x"])
	u["x"] = move_toward(float(u["x"]), x_t, speed * delta)


func _archer_shoot_target(u: Dictionary, i: int, enemy_idx: int, ux: float, archer_dmg: float, archer_cd: float) -> void:
	u["attack_timer"] = archer_cd * get_unit_cooldown_mult()
	play_sfx("bow")
	if _apply_dokkaebi_damage(enemy_idx, archer_dmg * get_unit_damage_mult(), "archer", i):
		_spawn_particles("hit", ux, 4)


func get_gate_attack_party() -> Dictionary:
	# Sprint 26 (20번): 귀문 공략 합동 파티 — 무관 전원 + 궁수 지원(min(무관 수 x1, 최대 2명))
	#  지원 궁수는 궁수 순번의 뒤쪽부터 뽑으므로, 남은 궁수는 17번 균등 배치로 다시 계산해도 차이가 1명 이내다.
	#  무관이 없으면 active=false (공략 자체가 열리지 않는다 — 기존 조건 유지)
	# Sprint 33 (seq 200): 쓰러진 무관은 투입 수에서 빼고, 지원 궁수 수가 활성 무관 수를 넘지 않게 한다
	#  (k = min(활성 무관 수 × archers_per_officer, archers_max, 보유 궁수, 활성 무관 수)). 활성 무관이 0명이면 파티 해산 → 궁수는 본진 방어 슬롯으로 복귀
	var officers: Array = []
	var archers: Array = []
	for ui in range(units.size()):
		var j := int(units[ui]["job"])
		if j == Job.OFFICER:
			officers.append(ui)
		elif j == Job.ARCHER:
			archers.append(ui)
	var alive_officers: Array = []
	for ui in officers:
		if not bool(units[ui].get("downed", false)):
			alive_officers.append(ui)
	var out := {"active": false, "kind": "", "officers": officers, "active_officers": alive_officers, "archers": [], "home_archers": archers, "total_archers": archers.size(), "support_count": 0}
	if not squad_order_active or alive_officers.is_empty():
		return out
	var kind := ""
	if squad_target_small_side != 0:
		var gi := get_small_gate_index(squad_target_small_side)
		if gi == -1 or bool(small_gates[gi].get("destroyed", false)) or phase != Phase.DAY:
			return out
		kind = "small_gate"
	elif squad_target_portal_idx >= 0 and squad_target_portal_idx < portals.size():
		if bool(portals[squad_target_portal_idx].get("destroyed", false)):
			return out
		kind = "portal"
	else:
		return out
	var per_off := int(balance.get_value("squad", "archers_per_officer", 1))
	var cap := int(balance.get_value("squad", "archers_max", 2))
	var k := mini(mini(alive_officers.size() * per_off, cap), archers.size())
	k = mini(maxi(0, k), alive_officers.size())
	var support: Array = []
	var home: Array = []
	for r in range(archers.size()):
		if r >= archers.size() - k:
			support.append(archers[r])
		else:
			home.append(archers[r])
	out["active"] = true
	out["kind"] = kind
	out["archers"] = support
	out["home_archers"] = home
	out["support_count"] = k
	return out


func _reset_gate_march_state() -> void:
	# Sprint 33: 귀문 공략 대열 상태 초기화 (새 명령·공략 종료·재시작)
	gate_march_valid = false
	gate_march_key = ""
	gate_march_alive_key = ""
	gate_march_front_d = 0.0
	gate_march_stage = "march"
	_gate_plan = {}


func _gate_party_target(gate_party: Dictionary) -> Dictionary:
	var kind := str(gate_party.get("kind", ""))
	if kind == "small_gate":
		var gi := get_small_gate_index(squad_target_small_side)
		if gi == -1:
			return {}
		return {"kind": kind, "index": gi, "x": float(small_gates[gi]["x"])}
	if kind == "portal":
		if squad_target_portal_idx < 0 or squad_target_portal_idx >= portals.size():
			return {}
		return {"kind": kind, "index": squad_target_portal_idx, "x": float(portals[squad_target_portal_idx]["x"])}
	return {}


func _find_closest_gate_threat(x_pos: float, max_dist: float) -> int:
	# Sprint 33: 귀문 공략 중 무관·궁병이 먼저 상대할 도깨비 — 날것·회유·어보 운반 제외, 수비 도깨비(role gate_guard) 포함
	var best := -1
	var best_d := max_dist
	for idx in range(dokkaebis.size()):
		var e: Dictionary = dokkaebis[idx]
		if bool(e.get("flying", false)) or bool(e.get("bribed", false)):
			continue
		if bool(e.get("carrying_seal", false)):
			continue
		if float(e.get("hp", 0.0)) <= 0.0:
			continue
		var d := absf(float(e["x"]) - x_pos)
		if d <= best_d:
			best_d = d
			best = idx
	return best


func _refresh_gate_assault_plan(gate_party: Dictionary, delta: float, off_spd: float, off_range: float) -> void:
	# Sprint 33 (seq 200): 귀문 공략 대열 계획 — 프레임마다 한 번 계산
	#  - 무관은 귀문에서 가까운 순으로 0번(선두)·1번… 슬롯을 잡고, 선두 기준 거리(front_d)를 공유
	#  - 대열이 갖춰져 있을 때만 front_d를 전진시킨다 — 뒤처진 무관이 있으면 앞선 무관은 그 자리에서 기다린다(속도 맞춤)
	#  - gate_rally_distance(150px)에서 한 번 집결한 뒤에만 gate_stand_offset(36px)까지 함께 돌입한다
	var plan := {"active": false}
	if not bool(gate_party.get("active", false)):
		_reset_gate_march_state()
		_gate_plan = plan
		return
	var info := _gate_party_target(gate_party)
	if info.is_empty():
		_reset_gate_march_state()
		_gate_plan = plan
		return
	var gate_x := float(info["x"])
	var home_dir := -1.0 if gate_x > 0.0 else 1.0
	var rally_d := float(balance.get_value("officer", "gate_rally_distance", 150.0))
	var stand_off := float(balance.get_value("officer", "gate_stand_offset", 36.0))
	var slot_sp_max := float(balance.get_value("officer", "gate_slot_spacing", 28.0))
	var col_sp := float(balance.get_value("officer", "gate_column_spacing", 28.0))
	var tol := float(balance.get_value("officer", "gate_form_tolerance", 6.0))
	var rear_off := float(balance.get_value("squad", "archer_rear_offset", 44.0))
	var rear_sp := float(balance.get_value("squad", "archer_rear_spacing", 22.0))
	var alive: Array = []
	for ui in (gate_party.get("officers", []) as Array):
		var uix := int(ui)
		if uix < 0 or uix >= units.size():
			continue
		if int(units[uix]["job"]) != Job.OFFICER or bool(units[uix].get("downed", false)):
			continue
		alive.append(uix)
	if alive.is_empty():
		_reset_gate_march_state()
		_gate_plan = plan
		return
	alive.sort()
	var key := "%s:%d" % [str(info["kind"]), int(info["index"])]
	var alive_key := ""
	for ui in alive:
		alive_key += "%d," % int(ui)
	if not gate_march_valid or gate_march_key != key or gate_march_alive_key != alive_key:
		# 새 명령·인원 변화: 귀문에 가까운 순으로 슬롯 배정, 선두의 현재 거리에서 대열 시작
		var order: Array = alive.duplicate()
		for ai in range(order.size()):
			for bi in range(ai + 1, order.size()):
				var da := (float(units[int(order[ai])]["x"]) - gate_x) * home_dir
				var db := (float(units[int(order[bi])]["x"]) - gate_x) * home_dir
				if db < da - 0.001 or (absf(db - da) <= 0.001 and int(order[bi]) < int(order[ai])):
					var tmp: Variant = order[ai]
					order[ai] = order[bi]
					order[bi] = tmp
		for r in range(order.size()):
			units[int(order[r])]["gate_slot"] = r
		var lead_d := (float(units[int(order[0])]["x"]) - gate_x) * home_dir
		gate_march_front_d = maxf(0.0, lead_d)
		gate_march_stage = "march" if gate_march_front_d > rally_d + 0.001 else "assault"
		gate_march_valid = true
		gate_march_key = key
		gate_march_alive_key = alive_key
	# 공격 대열 간격 = min(상한 28, (사거리 96 - 선두 자리 36) / (인원-1)) — 2~3명은 28 유지, 4명 20 · 5명 15 · 6명 12로 조여 전원 사거리 안
	var slot_sp := minf(slot_sp_max, (off_range - stand_off) / float(maxi(1, alive.size() - 1)))
	var cur_sp := col_sp if gate_march_stage == "march" else slot_sp
	var front := gate_march_front_d
	var formed := true
	for ui in alive:
		var k := int(units[ui].get("gate_slot", 0))
		var d := (float(units[ui]["x"]) - gate_x) * home_dir
		var target_d := front + float(k) * cur_sp
		if d - target_d > tol:
			formed = false
	if gate_march_stage == "march" and front <= rally_d + 0.001 and formed:
		# 집결 지점 도착 — 모든 무관이 제 대열 자리(±tol)에 모였으면 함께 돌입
		var ready := true
		for ui in alive:
			var k2 := int(units[ui].get("gate_slot", 0))
			var d2 := (float(units[ui]["x"]) - gate_x) * home_dir
			if absf(d2 - (front + float(k2) * col_sp)) > tol:
				ready = false
		if ready:
			gate_march_stage = "assault"
			cur_sp = slot_sp
	if formed:
		var limit_d := rally_d if gate_march_stage == "march" else stand_off
		gate_march_front_d = maxf(limit_d, front - off_spd * delta)
	front = gate_march_front_d
	var cur_sp2 := col_sp if gate_march_stage == "march" else slot_sp
	var officer_target_x: Dictionary = {}
	for ui in alive:
		var k3 := int(units[ui].get("gate_slot", 0))
		var td := front + float(k3) * cur_sp2
		officer_target_x[ui] = gate_x + home_dir * td
	var rear_d := front + float(maxi(0, alive.size() - 1)) * cur_sp2
	var archer_x: Dictionary = {}
	var support: Array = gate_party.get("archers", [])
	for r in range(support.size()):
		var aui := int(support[r])
		if aui < 0 or aui >= units.size() or int(units[aui]["job"]) != Job.ARCHER:
			continue
		archer_x[aui] = gate_x + home_dir * (rear_d + rear_off + float(r) * rear_sp)
	_gate_plan = {
		"active": true,
		"kind": str(info["kind"]),
		"index": int(info["index"]),
		"gate_x": gate_x,
		"home_dir": home_dir,
		"officers": alive,
		"stage": gate_march_stage,
		"front_d": front,
		"officer_target_x": officer_target_x,
		"archer_x": archer_x,
	}


func _update_archer_gate_attack(u: Dictionary, delta: float, speed: float, archer_dmg: float, archer_cd: float, unit_idx: int = -1) -> void:
	# Sprint 26 (20번): 공략 파티 궁수 — 귀문 지원 사격
	# Sprint 33 (seq 200): 무관 뒤 후열(archer_rear_offset·archer_rear_spacing)로 따라가며, 사거리 안 도깨비가 있으면 엄호 사격을 먼저 한다
	var plan: Dictionary = _gate_plan
	if not bool(plan.get("active", false)):
		return
	var px := float(plan["gate_x"])
	var small := str(plan["kind"]) == "small_gate"
	var ux := float(u["x"])
	var eff := get_effective_archer_range(ux)
	var enemy_idx := _find_closest_gate_threat(ux, eff)
	if enemy_idx != -1:
		if float(u["attack_timer"]) <= 0.0:
			var ex_atk := float(dokkaebis[enemy_idx]["x"])
			_archer_shoot_target(u, unit_idx, enemy_idx, ux, archer_dmg, archer_cd)
			_add_fx("arrow", ux, ex_atk, 0.25)
	elif absf(px - ux) <= eff:
		if float(u["attack_timer"]) <= 0.0:
			u["attack_timer"] = archer_cd * get_unit_cooldown_mult()
			if small:
				damage_small_gate(int(plan["index"]), archer_dmg * get_unit_damage_mult())
			else:
				damage_portal(int(plan["index"]), archer_dmg * get_unit_damage_mult())
			_add_fx("arrow", ux, px, 0.25)
			play_sfx("bow")
	var target_x := float((plan.get("archer_x", {}) as Dictionary).get(unit_idx, px))
	if absf(target_x - ux) > 0.5:
		u["facing"] = signf(target_x - ux)
		var move_spd := maxf(speed, float(balance.get_value("officer", "speed", 135.0)))
		u["x"] = move_toward(ux, target_x, move_spd * delta)


func _update_officer_gate_assault(u: Dictionary, i: int, delta: float, off_spd: float, off_dmg: float, off_range: float, off_cd: float) -> void:
	# Sprint 33 (seq 200): 귀문 공략 무관 — ① 자리 주변(gate_engage_radius)의 도깨비를 먼저 처치(추격은 gate_chase_limit 이내)
	#  ② 위협이 없으면 대열 자리로 복귀해 귀문을 창으로 공격
	var plan: Dictionary = _gate_plan
	if not bool(plan.get("active", false)):
		return
	var targets: Dictionary = plan.get("officer_target_x", {})
	if not targets.has(i):
		return
	var gate_x := float(plan["gate_x"])
	var home_dir := float(plan["home_dir"])
	var stage := str(plan["stage"])
	var target_x := float(targets[i])
	var ux := float(u["x"])
	var engage_r := float(balance.get_value("officer", "gate_engage_radius", 150.0))
	var chase_lim := float(balance.get_value("officer", "gate_chase_limit", 120.0))
	var min_gate_d := float(balance.get_value("officer", "gate_min_gate_dist", 12.0))
	var tgt := _find_closest_gate_threat(target_x, engage_r)
	if tgt != -1:
		u["officer_mode"] = "gate_fight"
		var ex := float(dokkaebis[tgt]["x"])
		var chase_x := clampf(ex, target_x - chase_lim, target_x + chase_lim)
		if (chase_x - gate_x) * home_dir < min_gate_d:
			chase_x = gate_x + home_dir * min_gate_d
		if absf(ex - ux) > 0.5:
			u["facing"] = signf(ex - ux)
		if absf(chase_x - ux) > 0.5:
			u["x"] = move_toward(ux, chase_x, off_spd * delta)
		if absf(ex - float(u["x"])) <= off_range and float(u["attack_timer"]) <= 0.0:
			var dir := signf(ex - float(u["x"]))
			if absf(dir) < 0.5:
				dir = signf(ex - gate_x)
			if absf(dir) < 0.5:
				dir = float(u.get("facing", 1.0))
			u["facing"] = dir
			u["attack_timer"] = off_cd * get_unit_cooldown_mult()
			u["thrust_timer"] = float(balance.get_value("officer", "thrust_anim_sec", 0.26))
			_add_fx("thrust", float(u["x"]), ex, 0.18)
			_spawn_particles("hit", float(u["x"]) + dir * off_range * 0.6, 3)
			play_sfx("hit")
			var killed := _apply_dokkaebi_damage(tgt, off_dmg * get_unit_damage_mult(), "officer", i)
			if not killed:
				_apply_spear_knockback(tgt, dir)
		return
	u["officer_mode"] = "gate" if stage == "assault" else "gate_move"
	if absf(target_x - ux) > 0.5:
		u["facing"] = signf(target_x - ux)
	var was_in_range := absf(gate_x - ux) <= off_range
	u["x"] = move_toward(ux, target_x, off_spd * delta)
	if was_in_range:
		if absf(gate_x - float(u["x"])) > 0.5:
			u["facing"] = signf(gate_x - float(u["x"]))
		if float(u["attack_timer"]) <= 0.0:
			u["attack_timer"] = off_cd * get_unit_cooldown_mult()
			u["thrust_timer"] = float(balance.get_value("officer", "thrust_anim_sec", 0.26))
			if str(plan["kind"]) == "small_gate":
				damage_small_gate(int(plan["index"]), off_dmg * get_unit_damage_mult())
				_spawn_particles("hit", float(u["x"]) + signf(gate_x - float(u["x"])) * off_range, 3)
			else:
				damage_portal(int(plan["index"]), off_dmg * get_unit_damage_mult())
			_add_fx("thrust", float(u["x"]), gate_x, 0.18)
			play_sfx("hit")


func get_officer_max_hp() -> float:
	return float(balance.get_value("officer", "max_hp", 8.0))


func get_officer_revive_cost() -> int:
	return maxi(1, int(balance.get_value("officer", "revive_coin_cost", 1)))


func get_officer_revive_prompt_text(u: Dictionary) -> String:
	# Sprint 28 (24번): 쓰러진 무관 위에 표시하는 안내 문구 (화면·테스트 공용)
	var cost := get_officer_revive_cost()
	var paid := clampi(int(u.get("revive_coins", 0)), 0, cost)
	var need := maxi(0, cost - paid)
	if need <= 0:
		return "쓰러짐"
	return "쓰러짐 · 엽전 %d닢 주기" % need


func _ensure_officer_stats(u: Dictionary) -> void:
	# Sprint 26 (19번): 무관 내구도 필드 지연 초기화 (구 세이브·전직 직후 호환)
	# Sprint 28 (24번): 구 세이브의 옛 최대 체력(36)은 새 최대 체력(8)으로 이전한다
	var cur_max := get_officer_max_hp()
	if float(u.get("max_hp", 0.0)) <= 0.0:
		u["max_hp"] = cur_max
		u["hp"] = float(u["max_hp"])
	elif float(u["max_hp"]) > cur_max + 0.01:
		u["max_hp"] = cur_max
		u["hp"] = minf(float(u.get("hp", cur_max)), cur_max)
	if not u.has("downed"):
		u["downed"] = false
	if not u.has("revive_coins"):
		u["revive_coins"] = 0
	if not u.has("facing"):
		u["facing"] = 1.0
	if not u.has("thrust_timer"):
		u["thrust_timer"] = 0.0
	if not u.has("officer_mode"):
		u["officer_mode"] = ""
	if not u.has("regen_delay"):
		u["regen_delay"] = 0.0
	if not u.has("gate_slot"):
		u["gate_slot"] = -1


func _officer_take_hit(ui: int, e: Dictionary) -> void:
	# Sprint 26 (19번): 무관 내구도 — 한 번에 도구를 빼앗기지 않고 HP가 깎인다.
	# Sprint 28 (24번): HP 0 → 쓰러진 자리에 누워 동전 대기. 자동 회복·자동 재기·도구 탈취 없음.
	if ui < 0 or ui >= units.size():
		return
	var u: Dictionary = units[ui]
	if int(u["job"]) != Job.OFFICER:
		return
	_ensure_officer_stats(u)
	if bool(u.get("downed", false)):
		return
	var base := float(balance.get_value("dokkaebi", "attack_damage", 7.0)) * float(e.get("damage_mult", 1.0))
	var dmg := base * float(balance.get_value("officer", "damage_taken_mult", 0.5))
	u["hp"] = maxf(0.0, float(u["hp"]) - dmg)
	u["hit_flash_until"] = anim_time + 0.12
	u["regen_delay"] = 0.0
	_spawn_particles("hit", float(u["x"]), 6)
	play_sfx("hit")
	_add_float_text("무관 HP %d/%d" % [int(ceil(float(u["hp"]))), int(float(u["max_hp"]))], float(u["x"]), Color(1.0, 0.72, 0.72))
	if float(u["hp"]) <= 0.0:
		u["downed"] = true
		_dash_unit_dirty = true
		u["officer_mode"] = "downed"
		u["attack_timer"] = 0.0
		add_banner("무관이 쓰러졌습니다! 세자가 곁에서 엽전 %d닢을 떨어뜨리면 일어납니다" % get_officer_revive_cost(), 3.0)


func _apply_spear_knockback(idx: int, dir: float) -> void:
	if idx < 0 or idx >= dokkaebis.size():
		return
	var e: Dictionary = dokkaebis[idx]
	if bool(e.get("flying", false)) or bool(e.get("carrying_seal", false)):
		return
	if str(e.get("role", "")) == "gate_guard":
		return
	var kb := float(balance.get_value("officer", "spear_knockback", 20.0))
	if str(e.get("variant", "")) == "brute":
		kb *= 0.35
	e["x"] = clampf(float(e["x"]) + dir * kb, world_min_x + 40.0, world_max_x - 40.0)


func _find_closest_ground_dokkaebi_for_officer(x_pos: float, max_dist: float) -> int:
	var best := -1
	var best_d := max_dist
	for i in range(dokkaebis.size()):
		var e: Dictionary = dokkaebis[i]
		if bool(e.get("flying", false)) or bool(e.get("bribed", false)):
			continue
		if bool(e.get("carrying_seal", false)):
			continue
		if str(e.get("role", "")) == "gate_guard":
			continue
		if float(e.get("hp", 0.0)) <= 0.0:
			continue
		var d := absf(float(e["x"]) - x_pos)
		if d <= best_d:
			best_d = d
			best = i
	return best


func _officer_side_targets(n: int) -> Vector2i:
	# Sprint 27 (23번): 무관 동·서 분배 목표 — 1명은 중앙(0), 2명 이상은 서쪽 ceil · 동쪽 floor (차이 ≤ 1)
	if n <= 1:
		return Vector2i(0, 0)
	return Vector2i((n + 1) / 2, n / 2)


func get_officer_slot_x(side: int, index: int) -> float:
	# 담당 성벽 대기 위치 (side 0 = 중앙 대기소 150)
	if side == 0:
		return float(balance.get_value("officer", "center_post_x", 150.0))
	var off := float(balance.get_value("officer", "wall_guard_standby_offset", 140.0))
	var spacing := float(balance.get_value("officer", "wall_guard_slot_spacing", 18.0))
	return _inner_wall_x_for_side(float(side)) - float(side) * (off + float(index) * spacing)


func get_officer_wall_stab_x(side: int, index: int) -> float:
	var off := float(balance.get_value("officer", "wall_stab_inside_offset", 40.0))
	var spacing := float(balance.get_value("officer", "wall_stab_slot_spacing", 12.0))
	return _inner_wall_x_for_side(float(side)) - float(side) * (off + float(index) * spacing)


func get_officer_block_stand_x(enemy_x: float, inward: float, index: int) -> float:
	var off := float(balance.get_value("officer", "block_stand_offset", 34.0))
	var spacing := float(balance.get_value("officer", "block_slot_spacing", 14.0))
	return enemy_x + inward * (off + float(index) * spacing)


func _officer_standby_x(u: Dictionary) -> float:
	var side := int(u.get("officer_slot_side", SLOT_UNASSIGNED))
	if side == SLOT_UNASSIGNED:
		side = 0
	var idx := int(u.get("officer_slot_index", 0)) if side != 0 else 0
	return get_officer_slot_x(side, idx)


func _officer_slot_valid(u: Dictionary, wt: int, et: int) -> bool:
	var side := int(u.get("officer_slot_side", SLOT_UNASSIGNED))
	var idx := int(u.get("officer_slot_index", 0))
	if side != -1 and side != 1:
		return false
	if idx < 0:
		return false
	return idx < wt if side < 0 else idx < et


func _set_officer_slot(u: Dictionary, side: int, index: int) -> void:
	var prev := int(u.get("officer_slot_side", SLOT_UNASSIGNED))
	u["officer_slot_side"] = side
	u["officer_slot_index"] = index
	if prev != side:
		u["officer_commit_side"] = 0


func rebalance_officer_slots() -> void:
	# Sprint 27 (23번): 안전 시점 전면 재균형 — 최소 이동(기존 담당 성벽 유지, 부족한 쪽만 이동)
	var offs: Array = []
	for ui in range(units.size()):
		if int(units[ui]["job"]) == Job.OFFICER:
			offs.append(ui)
	var n := offs.size()
	if n == 0:
		return
	if n == 1:
		_set_officer_slot(units[int(offs[0])], 0, 0)
		return
	var tg := _officer_side_targets(n)
	var wt := tg.x
	var et := tg.y
	var kept: Dictionary = {}
	var pool: Array = []
	for ui in offs:
		var u: Dictionary = units[ui]
		if _officer_slot_valid(u, wt, et):
			var key := "%d:%d" % [int(u["officer_slot_side"]), int(u["officer_slot_index"])]
			if not kept.has(key):
				kept[key] = ui
				continue
		pool.append(ui)
	if pool.is_empty():
		return
	var needed: Array = []
	for idx in range(wt):
		if not kept.has("-1:%d" % idx):
			needed.append({"side": -1, "index": idx})
	for idx in range(et):
		if not kept.has("1:%d" % idx):
			needed.append({"side": 1, "index": idx})
	if kept.is_empty():
		var order: Array = []
		for r in range(n):
			var side := -1 if r % 2 == 0 else 1
			order.append({"side": side, "index": r / 2})
		for pi in range(pool.size()):
			_set_officer_slot(units[int(pool[pi])], int(order[pi]["side"]), int(order[pi]["index"]))
		return
	for ui in pool:
		var ux := float(units[int(ui)]["x"])
		var best_i := 0
		var best_d := INF
		for ni in range(needed.size()):
			var sx := get_officer_slot_x(int(needed[ni]["side"]), int(needed[ni]["index"]))
			var d := absf(sx - ux)
			if d < best_d:
				best_d = d
				best_i = ni
		var pick: Dictionary = needed[best_i]
		needed.remove_at(best_i)
		_set_officer_slot(units[int(ui)], int(pick["side"]), int(pick["index"]))


func assign_missing_officer_slots() -> void:
	# Sprint 27 (23번): 야간·해질녘(고정 시간) — 기존 담당 성벽 유지, 신규 무관만 빈 자리로
	var offs: Array = []
	for ui in range(units.size()):
		if int(units[ui]["job"]) == Job.OFFICER:
			offs.append(ui)
	var n := offs.size()
	if n == 0:
		return
	if n == 1:
		var u1: Dictionary = units[int(offs[0])]
		if int(u1.get("officer_slot_side", SLOT_UNASSIGNED)) == SLOT_UNASSIGNED:
			_set_officer_slot(u1, 0, 0)
		return
	var pool: Array = []
	for ui in offs:
		var side := int(units[ui].get("officer_slot_side", SLOT_UNASSIGNED))
		if side == SLOT_UNASSIGNED or side == 0:
			pool.append(ui)
	if pool.is_empty():
		return
	var used_w: Dictionary = {}
	var used_e: Dictionary = {}
	for ui in offs:
		var side2 := int(units[ui].get("officer_slot_side", SLOT_UNASSIGNED))
		if side2 == SLOT_UNASSIGNED or side2 == 0:
			continue
		var idx2 := int(units[ui].get("officer_slot_index", 0))
		if side2 < 0:
			used_w[idx2] = true
		else:
			used_e[idx2] = true
	for ui in pool:
		var side3 := -1 if used_w.size() <= used_e.size() else 1
		var used: Dictionary = used_w if side3 < 0 else used_e
		var idx3 := 0
		while used.has(idx3):
			idx3 += 1
		used[idx3] = true
		_set_officer_slot(units[int(ui)], side3, idx3)


func _sync_officer_slots() -> void:
	if phase == Phase.DAY or phase == Phase.DAWN_SUMMARY:
		if _count_live_threats() == 0:
			rebalance_officer_slots()
		else:
			assign_missing_officer_slots()
	else:
		assign_missing_officer_slots()


func get_officer_defense_plan() -> Dictionary:
	# Sprint 27 (23번): 무관 동·서 분배 현황 (오버레이·테스트용)
	var offs: Array = []
	for ui in range(units.size()):
		if int(units[ui]["job"]) == Job.OFFICER:
			offs.append(ui)
	var n := offs.size()
	var entries: Array = []
	var west := 0
	var east := 0
	var center := 0
	var all_assigned := n > 0
	for ui in offs:
		var s := int(units[ui].get("officer_slot_side", SLOT_UNASSIGNED))
		if s == SLOT_UNASSIGNED or (n >= 2 and s == 0):
			all_assigned = false
			break
	if all_assigned:
		for ui in offs:
			var s2 := int(units[ui]["officer_slot_side"])
			var i2 := int(units[ui].get("officer_slot_index", 0))
			entries.append({"unit_idx": ui, "side": s2, "slot_index": i2, "x": get_officer_slot_x(s2, i2)})
			if s2 < 0:
				west += 1
			elif s2 > 0:
				east += 1
			else:
				center += 1
	else:
		for rank in range(n):
			var ui2 := int(offs[rank])
			if n == 1:
				entries.append({"unit_idx": ui2, "side": 0, "slot_index": 0, "x": get_officer_slot_x(0, 0)})
				center += 1
				continue
			var side := -1 if rank % 2 == 0 else 1
			var idx := rank / 2
			entries.append({"unit_idx": ui2, "side": side, "slot_index": idx, "x": get_officer_slot_x(side, idx)})
			if side < 0:
				west += 1
			else:
				east += 1
	return {"total": n, "west": west, "east": east, "center": center, "entries": entries}


func _dokkaebi_guard_side(e: Dictionary) -> int:
	# Sprint 27 (23번): 도깨비의 침입 방향 성벽 — 스폰 진영(e["side"]) 기준(중앙을 넘어가도 좌우가 바뀌지 않는다)
	var s := int(e.get("side", 0))
	if s < 0:
		return -1
	if s > 0:
		return 1
	return -1 if float(e.get("x", 0.0)) < 0.0 else 1


func get_officer_night_plan(ux: float, unit_idx: int = -1) -> Dictionary:
	# Sprint 26 (19번): 밤마다 무관이 능동 전투
	#  ① 성벽이 무너졌거나 도깨비가 안쪽으로 들어오면 → 몸빵(도깨비와 본진 사이에 서서 막고 어그로)
	#  ② 성벽이 서 있고 도깨비가 성벽에 붙으면 → 성벽 안쪽(get_officer_wall_stab_x)에서 창으로 찌르기
	#  ③ 위협이 없으면 빈 딕셔너리 → 자기 담당 성벽 대기 위치(단독 무관은 중앙 150)로 복귀
	# Sprint 27 (23번): 동·서 분산 배치 — 담당 성벽(guard_side)의 도깨비만 상대한다.
	#  - 단독 무관(side 0)은 위협받는 쪽으로 출동하고, 한쪽에 붙으면 그쪽 위협이 사라질 때까지 유지(좌우 왕복 방지)
	var guard_side := 0
	var slot_index := 0
	var commit_side := 0
	if unit_idx >= 0 and unit_idx < units.size():
		var uo: Dictionary = units[unit_idx]
		guard_side = int(uo.get("officer_slot_side", 0))
		if guard_side == SLOT_UNASSIGNED:
			guard_side = 0
		slot_index = int(uo.get("officer_slot_index", 0)) if guard_side != 0 else 0
		commit_side = int(uo.get("officer_commit_side", 0))
	var engage := float(balance.get_value("officer", "night_engage_radius", 620.0))
	var band := float(balance.get_value("officer", "wall_stab_band", 48.0))
	var best_w: Dictionary = {}
	var best_e: Dictionary = {}
	var score_w := INF
	var score_e := INF
	for i in range(dokkaebis.size()):
		var e: Dictionary = dokkaebis[i]
		if bool(e.get("flying", false)) or bool(e.get("bribed", false)):
			continue
		if bool(e.get("carrying_seal", false)):
			continue
		if str(e.get("role", "")) == "gate_guard":
			continue
		if float(e.get("hp", 0.0)) <= 0.0:
			continue
		var dside := _dokkaebi_guard_side(e)
		if guard_side != 0 and dside != guard_side:
			continue
		var ex := float(e["x"])
		var wall := _inner_wall_dict_for_side(float(dside))
		var wx := float(wall.get("x", dside * 1012.0)) if not wall.is_empty() else float(dside) * 1012.0
		var wall_up := not wall.is_empty() and int(wall.get("tier", 0)) > 0 and float(wall.get("hp", 0.0)) > 0.0 and not bool(wall.get("collapsed", false))
		var intruded := (dside < 0 and ex > wx) or (dside > 0 and ex < wx)
		if intruded or not wall_up:
			# 몸빵: 도깨비가 무관 또는 세자 반경 안에 들어왔을 때만
			if absf(ex - ux) > engage and absf(ex - king_x) > engage:
				continue
			var inward := -signf(ex) if absf(ex) > 1.0 else signf(ux - ex)
			if absf(inward) < 0.5:
				inward = -float(dside)
			var stand_x := get_officer_block_stand_x(ex, inward, slot_index)
			var score := absf(ex - ux) - 60.0
			if dside < 0:
				if score < score_w:
					score_w = score
					best_w = {"mode": "block", "enemy_idx": i, "stand_x": stand_x, "enemy_x": ex, "side": dside, "wall_x": wx, "slot_index": slot_index}
			else:
				if score < score_e:
					score_e = score
					best_e = {"mode": "block", "enemy_idx": i, "stand_x": stand_x, "enemy_x": ex, "side": dside, "wall_x": wx, "slot_index": slot_index}
		else:
			if absf(ex - wx) > band:
				continue
			# Sprint 27 (23번): 담당 성벽(또는 단독 무관이 달려갈 성벽)에 붙은 도깨비는 거리와 무관하게 창으로 찌르러 간다
			#  (성벽 밴드 안 = 이미 성벽을 공격 중인 도깨비 → 단독 무관도 중앙 150에서 달려간다)
			var stand_x2 := get_officer_wall_stab_x(dside, slot_index)
			var score2 := absf(stand_x2 - ux)
			if dside < 0:
				if score2 < score_w:
					score_w = score2
					best_w = {"mode": "wall", "enemy_idx": i, "stand_x": stand_x2, "enemy_x": ex, "side": dside, "wall_x": wx, "slot_index": slot_index}
			else:
				if score2 < score_e:
					score_e = score2
					best_e = {"mode": "wall", "enemy_idx": i, "stand_x": stand_x2, "enemy_x": ex, "side": dside, "wall_x": wx, "slot_index": slot_index}
	if guard_side < 0:
		return best_w
	if guard_side > 0:
		return best_e
	# 단독 무관(side 0): 위협받는 쪽 출동 + 한쪽 고정(왕복 방지)
	if commit_side < 0 and not best_w.is_empty():
		return best_w
	if commit_side > 0 and not best_e.is_empty():
		return best_e
	if best_w.is_empty():
		return best_e
	if best_e.is_empty():
		return best_w
	return best_w if score_w <= score_e else best_e


func _update_officer_night(u: Dictionary, i: int, delta: float, off_spd: float, off_dmg: float, off_range: float, off_cd: float) -> void:
	var ux := float(u["x"])
	var guard_side := int(u.get("officer_slot_side", 0))
	var standby_x := _officer_standby_x(u)
	var plan := get_officer_night_plan(ux, i)
	if plan.is_empty():
		# Sprint 27 (23번): 위협이 없으면 자기 담당 성벽 대기 위치(단독 무관은 중앙 150)로
		u["officer_mode"] = "idle"
		if guard_side == 0:
			u["officer_commit_side"] = 0
		if absf(standby_x - ux) > 4.0:
			u["facing"] = signf(standby_x - ux)
		u["x"] = move_toward(ux, standby_x, off_spd * delta)
		return
	var mode := str(plan["mode"])
	u["officer_mode"] = mode
	if guard_side == 0:
		# 단독 무관: 출동한 쪽에 고정 (반대쪽 위협이 생겨도 이쪽 위협이 사라질 때까지 유지)
		u["officer_commit_side"] = int(plan["side"])
	var stand_x := float(plan["stand_x"])
	var sidx := int(plan.get("slot_index", 0))
	var nx := move_toward(ux, stand_x, off_spd * delta)
	if mode == "block":
		# 몸빵: 이미 도깨비와 막아설 간격(block_stand_offset + 슬롯 간격 + 12) 안이면 그 자리를 지킨다
		# (도깨비가 돌진으로 지나쳐도 어그로가 무관에게 잡혀 있으므로 밀려나거나 쫓아가지 않는다)
		var ex_b := float(plan["enemy_x"])
		var hold_dist := float(balance.get_value("officer", "block_stand_offset", 34.0)) + float(balance.get_value("officer", "block_slot_spacing", 14.0)) * float(sidx) + 12.0
		if absf(ex_b - ux) <= hold_dist:
			nx = ux
	if mode == "wall":
		nx = _step_inside_wall_x(ux, stand_x, float(plan["wall_x"]), float(int(plan["side"])), off_spd * delta)
	if absf(nx - ux) > 0.5:
		u["facing"] = signf(nx - ux)
	u["x"] = nx
	var tgt := _find_closest_ground_dokkaebi_for_officer(float(u["x"]), off_range)
	if tgt != -1 and float(u["attack_timer"]) <= 0.0:
		var dir := signf(float(dokkaebis[tgt]["x"]) - float(u["x"]))
		if absf(dir) < 0.5:
			# 겹쳐 있을 때는 막아설 상대 쪽(성벽/들판 방향)을 향해 찌른다 — 안쪽(본진 쪽)으로 밀어내지 않는다
			dir = signf(float(plan["enemy_x"]) - float(u["x"]))
		if absf(dir) < 0.5:
			dir = float(int(plan["side"]))
		if absf(dir) < 0.5:
			dir = float(u.get("facing", 1.0))
		u["facing"] = dir
		u["attack_timer"] = off_cd * get_unit_cooldown_mult()
		u["thrust_timer"] = float(balance.get_value("officer", "thrust_anim_sec", 0.26))
		_add_fx("thrust", float(u["x"]), float(dokkaebis[tgt]["x"]), 0.18)
		play_sfx("hit")
		var killed := _apply_dokkaebi_damage(tgt, off_dmg * get_unit_damage_mult(), "officer", i)
		if not killed and dir == float(int(plan["side"])):
			# 넉백은 성벽/들판 쪽(바깥)으로만 — 본진 쪽으로 밀어내지 않는다
			_apply_spear_knockback(tgt, dir)


func _rebuild_officer_unit_indices() -> void:
	# Sprint 30: 성능 — 무관만 따로 모은 인덱스 목록 (매 도깨비가 전체 백성을 훑지 않도록)
	_officer_unit_indices.clear()
	for ui in range(units.size()):
		if int(units[ui]["job"]) == Job.OFFICER:
			_officer_unit_indices.append(ui)


func _find_taunting_officer(x_pos: float, max_dist: float) -> int:
	# Sprint 26 (19번): 몸빵 중인 무관 — 도깨비가 이 무관을 먼저 상대하게 어그로
	var best := -1
	var best_d := max_dist
	for ui in _officer_unit_indices:
		if ui >= units.size():
			continue
		var u: Dictionary = units[ui]
		if int(u["job"]) != Job.OFFICER:
			continue
		if bool(u.get("downed", false)):
			continue
		if str(u.get("officer_mode", "")) != "block":
			continue
		var d := absf(float(u["x"]) - x_pos)
		if d <= best_d:
			best_d = d
			best = ui
	return best


func _restore_officers_after_night() -> void:
	# Sprint 26 (19번) → Sprint 28 (24번): 새벽 정산은 서 있는 무관의 HP만 회복한다.
	# 쓰러진 무관은 새벽이 와도 스스로 일어나지 않는다 — 쓰러진 자리에 누운 채 엽전을 기다린다.
	for u in units:
		if int(u["job"]) != Job.OFFICER:
			continue
		_ensure_officer_stats(u)
		if bool(u.get("downed", false)):
			u["hp"] = 0.0
			u["officer_mode"] = "downed"
			continue
		u["hp"] = float(u["max_hp"])
		u["officer_mode"] = "idle"


# =========================================================
# Sprint 34A: 해질녘 귀가 — 농민·목수가 하던 일을 멈추고 마을 안쪽 안전 구역으로 돌아온다
#  · 안전 구역 = 안쪽 성벽(기본 성벽) 선에서 wall_margin(72px) 들어온 마을 안쪽
#  · 들고 있던 엽전(carry_coins)·작업 진행률(site build_work/tree cut_work/work_timer)은 그대로 보존
#  · 해질녘 15초 안에 도착 못 하면 timeout_sec 클램프, 밤 진입 시 밖에 남은 유닛은 안전 구역으로 즉시 정렬
# =========================================================
func _has_collapsed_wall_to_rebuild() -> bool:
	for w in walls:
		if bool(w.get("collapsed", false)) and int(w["tier"]) == 0:
			return true
	return false


func get_dusk_safe_bounds() -> Vector2:
	var wx_l := _inner_wall_x_for_side(-1.0)
	var wx_r := _inner_wall_x_for_side(1.0)
	var margin := float(balance.get_value("dusk_homing", "wall_margin", 72.0))
	var lo := minf(wx_l, wx_r) + margin
	var hi := maxf(wx_l, wx_r) - margin
	if hi < lo:
		lo = 0.0
		hi = 0.0
	return Vector2(lo, hi)


func is_in_dusk_safe_zone(x: float) -> bool:
	var b := get_dusk_safe_bounds()
	return x >= b.x and x <= b.y


func get_dusk_safe_x(job: int, unit_idx: int) -> float:
	# 본진 중심 좌우로 직업별 거리대(농민 104~ · 목수 176~)에서 겹치지 않게 흩어 선다
	var b := get_dusk_safe_bounds()
	var tc := float(town_center.get("x", 0.0))
	var base := float(balance.get_value("dusk_homing", "farmer_offset" if job == Job.FARMER else "builder_offset", 104.0 if job == Job.FARMER else 176.0))
	var step := float(balance.get_value("dusk_homing", "spread_step", 28.0))
	var slots := maxi(1, int(balance.get_value("dusk_homing", "spread_slots", 6)))
	var slot := absi(unit_idx) % slots
	var side := -1.0 if (absi(unit_idx) % 2) == 0 else 1.0
	var dist := base + float(slot / 2) * step
	return clampf(tc + side * dist, b.x, b.y)


func _dusk_homing_active() -> bool:
	# 해질녘 경고(DUSK_WARNING)에 들어서면서 켜지고 아침(DAY)에 꺼진다 — 실제 플레이에서는 항상 해질녘을 거쳐 밤이 온다
	if not bool(balance.get_value("dusk_homing", "enabled", true)):
		return false
	return dusk_homing_today and (phase == Phase.DUSK_WARNING or phase == Phase.NIGHT or phase == Phase.DAWN_SUMMARY)


func _dusk_work_snapshot(u: Dictionary) -> Dictionary:
	# 귀가 시점의 작업 상태 기록 (보존 확인용 — 실제 진행률은 site build_work/tree cut_work/work_timer에 남는다)
	return {
		"work_kind": str(u.get("work_kind", "")),
		"resume_x": float(u.get("resume_x", -1.0)),
		"carry_coins": int(u.get("carry_coins", 0)),
		"work_timer": float(u.get("work_timer", 0.0)),
	}


func _step_dusk_home(u: Dictionary, unit_idx: int, delta: float, speed: float) -> void:
	# DUSK_WARNING: 빠른 걸음(speed_mult)으로 안전 구역까지 이동(작업 중단)
	#  NIGHT·DAWN: 안전 구역 밖이면 즉시 클램프 — 밤새 외곽 잔류 0명
	var job := int(u["job"])
	if not bool(u.get("dusk_returning", false)):
		u["dusk_returning"] = true
		u["dusk_elapsed"] = 0.0
		u["dusk_arrived"] = false
		u["dusk_clamped"] = false
		u["dusk_resumed"] = false
		u["dusk_target_x"] = get_dusk_safe_x(job, unit_idx)
		u["dusk_work_snapshot"] = _dusk_work_snapshot(u)
	var tx := clampf(float(u.get("dusk_target_x", get_dusk_safe_x(job, unit_idx))), world_min_x + 20.0, world_max_x - 20.0)
	var ux := float(u["x"])
	var arrive_r := float(balance.get_value("dusk_homing", "arrive_radius", 24.0))
	if phase == Phase.DUSK_WARNING:
		u["dusk_elapsed"] = float(u.get("dusk_elapsed", 0.0)) + delta
		if not bool(u.get("dusk_arrived", false)):
			var spd := speed * float(balance.get_value("dusk_homing", "speed_mult", 1.6))
			var nx := move_toward(ux, tx, spd * delta)
			u["x"] = nx
			if absf(tx - ux) > 0.5:
				u["facing"] = signf(tx - ux)
			if absf(nx - tx) <= arrive_r:
				u["dusk_arrived"] = true
			var timeout := float(balance.get_value("dusk_homing", "timeout_sec", 15.0))
			if not bool(u.get("dusk_arrived", false)) and float(u.get("dusk_elapsed", 0.0)) >= timeout:
				# 타임아웃 클램프: 해질녘 15초 안에 못 들어오면 안쪽 성벽 안(경계 안쪽)으로 정렬
				if not is_in_dusk_safe_zone(float(u["x"])):
					var sb := get_dusk_safe_bounds()
					u["x"] = clampf(float(u["x"]), sb.x, sb.y)
					u["dusk_clamped"] = true
				u["dusk_arrived"] = true
	else:
		# NIGHT·DAWN: 안전 구역 밖이면 안쪽 성벽 안(경계 안쪽)으로 즉시 클램프 — 밤새 외곽 잔류 0명
		if not is_in_dusk_safe_zone(ux):
			var sb2 := get_dusk_safe_bounds()
			u["x"] = clampf(ux, sb2.x, sb2.y)
			u["dusk_clamped"] = true
		u["dusk_arrived"] = true


func _enforce_dusk_shelter() -> void:
	# 밤 진입 시 호출 — 농민·목수 전원을 안전 구역 안으로 정렬 (밤새 외곽 잔류 0명 보장)
	if not bool(balance.get_value("dusk_homing", "enabled", true)):
		return
	for i in range(units.size()):
		var u: Dictionary = units[i]
		var job := int(u["job"])
		if job != Job.FARMER and job != Job.BUILDER:
			continue
		if not bool(u.get("dusk_returning", false)):
			u["dusk_returning"] = true
			u["dusk_elapsed"] = 0.0
			u["dusk_target_x"] = get_dusk_safe_x(job, i)
			u["dusk_work_snapshot"] = _dusk_work_snapshot(u)
		var sb := get_dusk_safe_bounds()
		if not is_in_dusk_safe_zone(float(u["x"])):
			u["x"] = clampf(float(u["x"]), sb.x, sb.y)
			u["dusk_clamped"] = true
		u["dusk_arrived"] = true


func _reset_dusk_homing_on_day() -> void:
	# 아침(DAY): 귀가 플래그만 해제 — 들고 있던 엽전·작업 진행률·중단 위치(resume_x/farm_plot_x)는 그대로 보존
	for u in units:
		var job := int(u.get("job", -1))
		if job != Job.FARMER and job != Job.BUILDER:
			continue
		u["dusk_returning"] = false
		u["dusk_arrived"] = false
		u["dusk_elapsed"] = 0.0
		u["dusk_clamped"] = false
		u["dusk_target_x"] = float(u["x"])
		u["dusk_resumed"] = true


func _morning_commute_mult(u: Dictionary) -> float:
	# Sprint 34A: 아침(DAY)에 안전 구역에서 중단했던 작업지로 돌아가는 길은 귀가와 같은 빠른 걸음(speed_mult)
	if phase == Phase.DAY and (bool(u.get("dusk_resumed", false)) or bool(u.get("dusk_returning", false))):
		return float(balance.get_value("dusk_homing", "speed_mult", 1.6))
	return 1.0


func _update_units(delta: float) -> void:
	if debug_lineup_freeze:
		return
	_unit_frame_tick += 1
	_rebuild_officer_unit_indices()
	_dok_pos_active = true
	_rebuild_dok_pos_cache()
	_assign_shop_tools()
	# Sprint 27 (22·23번): 방어선 슬롯 동기화 — 안전 시점에만 전면 재균형, 전투 중에는 기존 슬롯 고정 + 미배정만 배정
	_sync_archer_slots()
	_sync_officer_slots()
	var speed := float(balance.get_value("units", "peasant_speed", 115.0))
	var archer_dmg := float(balance.get_value("units", "archer_attack_damage", 1.5))
	var archer_range := float(balance.get_value("units", "archer_attack_range", 220.0))
	var archer_cd := float(balance.get_value("units", "archer_attack_cooldown_sec", 1.1))
	var farm_income := int(balance.get_value("units", "farmer_income", 1))
	var farm_interval := get_farm_interval()
	var repair_rate := float(balance.get_value("walls", "repair_per_sec", 4.0))
	var off_spd := float(balance.get_value("officer", "speed", 135.0))
	var off_dmg := float(balance.get_value("officer", "attack_damage", 4.0))
	var off_range := float(balance.get_value("officer", "attack_range", 96.0))
	var off_cd := float(balance.get_value("officer", "attack_cooldown_sec", 0.9))
	# Sprint 26 (17·20번): 이번 프레임 귀문 공략 파티와 궁수 동·서 균등 배치를 먼저 계산한다
	var gate_party := get_gate_attack_party()
	var gate_party_archers: Array = gate_party.get("archers", [])
	# Sprint 33 (seq 200): 무관 대열·궁병 후열 계획을 프레임마다 한 번 갱신
	_refresh_gate_assault_plan(gate_party, delta, off_spd, off_range)
	var archer_plan := get_archer_defense_plan(gate_party_archers)
	var archer_slots: Dictionary = {}
	for ent in (archer_plan.get("entries", []) as Array):
		archer_slots[int(ent["unit_idx"])] = ent
	# Sprint 30: 성능 — 이번 프레임에 벌목 주문이 하나라도 있는지 한 번만 확인 (목수마다 130여 그루 전체 순회 방지)
	var any_tree_orders := false
	for t_ord in trees:
		if str(t_ord.get("group", "")) == "" and int(t_ord.get("cut_orders", 0)) > 0 and bool(t_ord.get("alive", true)):
			any_tree_orders = true
			break
	var cn_cfg: Dictionary = balance.data.get("construction", {}) if balance.data.get("construction", {}) is Dictionary else {}
	var max_builders := int(cn_cfg.get("max_builders_per_site", 5))
	var night_pause := bool(cn_cfg.get("night_pause", true))
	var sites: Array[Dictionary] = _get_construction_sites()
	for site in sites:
		site["assigned_builders"] = 0
		site["working_builders"] = 0

	for i in range(units.size()):
		var u: Dictionary = units[i]
		var job := int(u["job"])
		var ux := float(u["x"])

		# Sprint 34A: 해질녘·밤·새벽 — 농민·목수는 귀가/대기를 우선한다 (들고 있던 엽전은 그대로 보존)
		#  단, 무너진 성벽 긴급 복구(성벽 안쪽 72px)는 목수에 한해 밤에도 계속 허용한다.
		if (job == Job.FARMER or job == Job.BUILDER) and _dusk_homing_active():
			var allow_emergency := job == Job.BUILDER and bool(balance.get_value("dusk_homing", "emergency_rebuild_allowed", true)) and _has_collapsed_wall_to_rebuild()
			if not allow_emergency:
				_step_dusk_home(u, i, delta, speed)
				continue
		# Sprint 18: 세자가 가까이에서 천천히 움직이거나 멈추면 보유 엽전을 하나씩 뱉어 바닥에 떨어뜨린다
		if _update_carried_delivery(u, delta):
			continue

		match job:
			Job.PEASANT:
				u["x"] = move_toward(ux, 0.0, speed * delta)
			Job.ARCHER:
				u["attack_timer"] = maxf(0.0, float(u["attack_timer"]) - delta)
				var eff_range := get_effective_archer_range(ux)
				# Sprint 26 (20번): 귀문 공략 파티에 뽑힌 궁수는 귀문으로 가서 지원 사격
				if gate_party_archers.has(i):
					_update_archer_gate_attack(u, delta, speed, archer_dmg, archer_cd, i)
				elif phase == Phase.NIGHT:
					# Sprint 27 (22번): 야간에는 고정 슬롯을 지킨다 — 사격과 슬롯 복귀를 동시에(사격이 끊기지 않음)
					var enemy_idx_n := _find_closest_dokkaebi(ux, eff_range, false)
					if enemy_idx_n != -1 and float(u["attack_timer"]) <= 0.0:
						_archer_shoot_target(u, i, enemy_idx_n, ux, archer_dmg, archer_cd)
					_archer_move_to_defense_slot(u, i, delta, speed, archer_slots)
				else:
					var enemy_idx := _find_closest_dokkaebi(ux, eff_range, false)
					if enemy_idx != -1:
						if float(u["attack_timer"]) <= 0.0:
							_archer_shoot_target(u, i, enemy_idx, ux, archer_dmg, archer_cd)
					elif is_archer_hunting_allowed():
						var w_idx := _find_closest_wildlife(ux, get_archer_hunt_search_range(ux))
						if w_idx != -1:
							var wx := float(wildlife[w_idx]["x"])
							var dist := absf(wx - ux)
							if dist <= eff_range:
								if float(u["attack_timer"]) <= 0.0:
									wildlife[w_idx]["hp"] = float(wildlife[w_idx]["hp"]) - archer_dmg * get_unit_damage_mult()
									u["attack_timer"] = archer_cd * get_unit_cooldown_mult()
									play_sfx("bow")
									if float(wildlife[w_idx]["hp"]) <= 0.0:
										var reward := get_hunt_reward(int(wildlife[w_idx]["reward"]))
										wildlife.remove_at(w_idx)
										total_wildlife_hunted += 1
										total_hunt_coins += reward
										# Sprint 18: 사냥 엽전은 자동 입금되지 않는다 — 활잡이가 들고 있다가 세자 앞에서 뱉는다 (상한 11)
										_give_unit_coins(u, reward, ux)
							else:
								u["x"] = move_toward(ux, wx, speed * 0.85 * delta)
						else:
							# Sprint 26 (17번): 사냥감이 없으면 귀문 공략에서 복귀한 궁수도 자기 방어선(균등 배치)으로 돌아간다
							_archer_move_to_defense_slot(u, i, delta, speed, archer_slots)
					else:
						# Sprint 27 (22번): 낮·해질녘 방어선도 자기 고정 슬롯으로 이동
						_archer_move_to_defense_slot(u, i, delta, speed, archer_slots)
			Job.BUILDER:
				# Sprint 18 목수 우선순위 — ① 무너진 성벽 긴급 복구 → ② 건축 사이트(여러 목수 가속, 밤 중단) → ③ 벌목 → ④ 성벽 수리
				var busy := false
				var collapsed_idx := -1
				for wi in range(walls.size()):
					if bool(walls[wi].get("collapsed", false)) and int(walls[wi]["tier"]) == 0:
						collapsed_idx = wi
						break
				if collapsed_idx != -1:
					# Sprint 26 (18번): 긴급 복구는 성벽 안쪽(벽선에서 안쪽 72px)에서 — 이동 경로도 안쪽 유지
					var cw_wall: Dictionary = walls[collapsed_idx]
					var cwx := get_wall_inside_x(cw_wall)
					u["x"] = _step_inside_wall_x(ux, cwx, float(cw_wall["x"]), signf(float(cw_wall.get("side", -1 if float(cw_wall["x"]) < 0.0 else 1))), speed * 1.15 * delta)
					if absf(float(u["x"]) - cwx) < 35.0:
						walls[collapsed_idx]["emergency_work"] = float(walls[collapsed_idx].get("emergency_work", 0.0)) + delta * get_builder_repair_mult()
						if float(walls[collapsed_idx]["emergency_work"]) >= float(balance.get_value("wall_defense", "emergency_rebuild_sec", 3.0)):
							walls[collapsed_idx]["collapsed"] = false
							walls[collapsed_idx]["emergency_work"] = 0.0
							walls[collapsed_idx]["tier"] = 1
							var hp_arr: Array = balance.get_value("walls", "hp_by_tier", [0, 30, 70, 140])
							var reb_hp := float(hp_arr[1]) * float(balance.get_value("wall_defense", "emergency_rebuild_hp_ratio", 0.5))
							walls[collapsed_idx]["max_hp"] = float(hp_arr[1])
							walls[collapsed_idx]["hp"] = reb_hp
							if emergency_wall_idx == collapsed_idx:
								emergency_wall_idx = -1
							add_banner("목수가 성벽을 긴급 복구했습니다! (목책 Lv.1, HP %.0f)" % reb_hp, 3.0)
							_spawn_particles("build", cwx, 12)
							play_sfx("build")
					busy = true
				# Sprint 34A: 해질녘·밤·새벽 — 긴급 복구 외의 작업은 멈추고 안전 구역으로 귀가/대기
				if not busy and _dusk_homing_active():
					_step_dusk_home(u, i, delta, speed)
					busy = true
				if not busy and (not night_pause or (phase != Phase.NIGHT)):
					# ② 건축 사이트 — Sprint 25: 여러 현장이면 흩어서 배정, 한 현장에 여럿이면 협동 가속 (사이트당 최대 5명)
					# Sprint 34A: 어제 하던 건설 위치(resume_x)가 아직 공사 중이면 그 현장을 먼저 이어 짓는다
					var site := _pick_construction_site(sites, ux, max_builders, float(u.get("resume_x", -1.0)) if str(u.get("work_kind", "")) == "site" else -1.0)
					if not site.is_empty():
						site["assigned_builders"] = int(site.get("assigned_builders", 0)) + 1
						var sx := float(site.get("x", 0.0))
						u["work_kind"] = "site"
						u["resume_x"] = sx
						u["x"] = move_toward(ux, sx, speed * 1.1 * _morning_commute_mult(u) * delta)
						if absf(float(u["x"]) - sx) < 40.0:
							u["dusk_resumed"] = false
							u["dusk_returning"] = false
							# 실제 작업 중인 목수 수를 세어 두고, 유닛 루프가 끝난 뒤 한 번에 진행률을 올린다
							# (목수 수 가속: 1명 x1.0 · 2명 x1.6 · 3명 x2.1 · 4명 x2.5 · 5명 x2.8 — build_sec는 목수 1명 기준)
							site["working_builders"] = int(site.get("working_builders", 0)) + 1
							u["attack_timer"] = 0.25
						busy = true
				if not busy:
					# ③ 벌목 (숲 cut_orders만큼 나무 베기)
					for f in forests:
						if int(f.get("cut_orders", 0)) > 0 and int(f.get("trees_left", 0)) > 0 and not bool(f.get("gone", false)):
							var fsx := float(f.get("sign_x", f["x"]))
							u["work_kind"] = "cut"
							u["resume_x"] = fsx
							u["x"] = move_toward(ux, fsx, speed * _morning_commute_mult(u) * delta)
							if absf(float(u["x"]) - fsx) < 35.0:
								u["dusk_resumed"] = false
								u["dusk_returning"] = false
								var cut_time := float(balance.get_value("builder_work", "cut_time_per_tree", 2.0))
								f["cut_work"] = float(f.get("cut_work", 0.0)) + delta
								while float(f["cut_work"]) >= cut_time and int(f.get("trees_left", 0)) > 0 and int(f.get("cut_orders", 0)) > 0:
									f["cut_work"] = float(f["cut_work"]) - cut_time
									f["trees_left"] = int(f["trees_left"]) - 1
									f["cut_orders"] = int(f["cut_orders"]) - 1
									var cut_t_obj := _cut_next_tree_in_group(str(f.get("id", "")), i)
									_spawn_particles("build", float(cut_t_obj.get("x", fsx)), 6)
									_on_forest_tree_cut(f)
							busy = true
							break
				if not busy and any_tree_orders:
					# ③-b 흩어진 나무 벌목 (나무별 cut_orders — 비용 슬롯을 채우면 지정됨)
					for t in trees:
						if str(t.get("group", "")) == "" and int(t.get("cut_orders", 0)) > 0 and bool(t.get("alive", true)):
							var trx := float(t["x"])
							u["work_kind"] = "cut"
							u["resume_x"] = trx
							u["x"] = move_toward(ux, trx, speed * _morning_commute_mult(u) * delta)
							if absf(float(u["x"]) - trx) < 35.0:
								u["dusk_resumed"] = false
								u["dusk_returning"] = false
								var cut_time_t := float(balance.get_value("builder_work", "cut_time_per_tree", 2.0))
								t["cut_work"] = float(t.get("cut_work", 0.0)) + delta
								while float(t["cut_work"]) >= cut_time_t and int(t.get("cut_orders", 0)) > 0 and bool(t.get("alive", true)):
									t["cut_work"] = float(t["cut_work"]) - cut_time_t
									t["cut_orders"] = int(t["cut_orders"]) - 1
									_cut_tree(t, i)
							busy = true
							break
				if not busy:
					var damaged := _find_damaged_wall()
					if damaged != -1:
						# Sprint 26 (18번): 성벽 수리도 벽 위가 아니라 안쪽 72px 지점에서 (도깨비 타격 밴드 32px 밖 + 여유)
						var dw_wall: Dictionary = walls[damaged]
						var dwx := get_wall_inside_x(dw_wall)
						u["work_kind"] = "repair"
						u["resume_x"] = dwx
						var dw_wx := float(dw_wall["x"])
						u["x"] = _step_inside_wall_x(ux, dwx, dw_wx, signf(float(dw_wall.get("side", -1 if dw_wx < 0.0 else 1))), speed * _morning_commute_mult(u) * delta)
						if absf(float(u["x"]) - dwx) < 35.0:
							u["dusk_resumed"] = false
							u["dusk_returning"] = false
							# Sprint 14: 도깨비가 성벽에 붙어 있는 동안에는 수리가 막힌다 (긴장감)
							if _find_closest_dokkaebi(dw_wx, 80.0) == -1:
								walls[damaged]["hp"] = minf(float(walls[damaged]["max_hp"]), float(walls[damaged]["hp"]) + repair_rate * get_builder_repair_mult() * delta)
					else:
						u["x"] = move_toward(ux, 40.0, speed * 0.6 * delta)
					if emergency_wall_idx != -1 and not bool(walls[emergency_wall_idx].get("collapsed", false)):
						emergency_wall_idx = -1
			Job.FARMER:
				var built_plots: Array = []
				for fp in farm_plots:
					if fp.get("built", false):
						built_plots.append(fp)
				if _dusk_homing_active():
					# Sprint 34A: 해질녘·밤·새벽 — 농사일을 멈추고 마을 안쪽 안전 구역으로 귀가/대기
					#  (남은 work_timer·들고 있던 엽전·작업하던 농지 farm_plot_x는 그대로 보존)
					_step_dusk_home(u, i, delta, speed)
				elif not built_plots.is_empty():
					# Sprint 34A: 어제 일하던 농지(farm_plot_x)가 아직 있으면 그 농지부터 이어서 일한다
					var plot: Dictionary = {}
					var saved_px := float(u.get("farm_plot_x", -1.0e9))
					if saved_px > -1.0e8:
						for fp2 in built_plots:
							if absf(float(fp2["x"]) - saved_px) <= 1.0:
								plot = fp2
								break
					if plot.is_empty():
						plot = built_plots[i % built_plots.size()]
					var px := float(plot["x"])
					u["x"] = move_toward(ux, px, speed * _morning_commute_mult(u) * delta)
					u["work_kind"] = "farm"
					u["farm_plot_x"] = px
					u["resume_x"] = px
					if absf(float(u["x"]) - px) < 30.0:
						u["dusk_resumed"] = false
						u["dusk_returning"] = false
						u["work_timer"] = float(u["work_timer"]) - delta
						if float(u["work_timer"]) <= 0.0:
							u["work_timer"] = farm_interval
							var f_gain := farm_income + (1 if statue_harvest else 0)
							total_farm_coins += f_gain
							# Sprint 18: 수확 엽전은 농민이 들고 있다가 세자 앞에서 뱉는다 (상한 14)
							_give_unit_coins(u, f_gain, px)
				else:
					u["x"] = move_toward(ux, 0.0, speed * delta)
			Job.OFFICER:
				_ensure_officer_stats(u)
				u["attack_timer"] = maxf(0.0, float(u["attack_timer"]) - delta)
				u["thrust_timer"] = maxf(0.0, float(u.get("thrust_timer", 0.0)) - delta)
				if bool(u.get("downed", false)):
					# Sprint 28 (24번): 쓰러진 자리에 그대로 누워 있다 — 자동 회복·자동 재기·대기 위치 이동 없음
					#  (세자가 곁에서 엽전을 떨어뜨리면 _try_revive_officer_with_coin → _revive_officer로 일어난다)
					u["hp"] = 0.0
					u["officer_mode"] = "downed"
					u["regen_delay"] = 0.0
				elif squad_order_active and squad_target_small_side != 0:
					# Sprint 17: 1차 작은 귀문 공략 — 낮에만 공격, 밤에는 해제되고 수비로 복귀
					var sg_idx := get_small_gate_index(squad_target_small_side)
					if sg_idx == -1 or bool(small_gates[sg_idx].get("destroyed", false)) or phase != Phase.DAY:
						squad_order_active = false
						squad_target_small_side = 0
						u["officer_mode"] = "idle"
						u["x"] = move_toward(ux, _officer_standby_x(u), off_spd * delta)
					else:
						# Sprint 33 (seq 200): 집결 이동 · 도깨비 우선 교전 · 귀문 공격
						_update_officer_gate_assault(u, i, delta, off_spd, off_dmg, off_range, off_cd)
				elif squad_order_active and squad_target_portal_idx >= 0 and squad_target_portal_idx < portals.size():
					var p: Dictionary = portals[squad_target_portal_idx]
					if not p.get("destroyed", false):
						_update_officer_gate_assault(u, i, delta, off_spd, off_dmg, off_range, off_cd)
					else:
						squad_order_active = false
						u["officer_mode"] = "idle"
						u["x"] = move_toward(ux, _officer_standby_x(u), off_spd * delta)
				elif phase == Phase.NIGHT:
					# Sprint 26 (19번): 밤마다 능동 전투 — 성벽 안쪽 창 찌르기 / 붕괴·진입 시 몸빵 / 위협 없으면 대기 복귀
					# Sprint 27 (23번): 담당 성벽(동·서) 안에서만 — 복귀 후에도 자기 성벽 대기 위치로 돌아간다
					_update_officer_night(u, i, delta, off_spd, off_dmg, off_range, off_cd)
				else:
					# Sprint 27 (23번): 낮 대기 — 2명 이상은 담당 성벽 대기 위치, 단독 무관은 중앙(150)
					u["officer_mode"] = "idle"
					var idle_x := _officer_standby_x(u)
					if absf(idle_x - ux) > 0.5:
						u["facing"] = signf(idle_x - ux)
					u["x"] = move_toward(ux, idle_x, off_spd * delta)

	# 건축 진행률: 이번 프레임에 실제로 작업한 목수 수(1~5명)에 따라 가속해 한 번에 반영
	for site in sites:
		var wb := int(site.get("working_builders", 0))
		if wb <= 0 or not bool(site.get("constructing", false)):
			continue
		var bsec := float(site.get("build_sec", 0.0))
		if bsec <= 0.0:
			bsec = _construction_sec(str(site.get("build_key", "outpost")))
			site["build_sec"] = bsec
		if str(site.get("build_key", "")) == "":
			site["build_key"] = "outpost"
		site["build_work"] = float(site.get("build_work", 0.0)) + delta * _builder_factor(mini(wb, max_builders))
		if float(site["build_work"]) >= bsec:
			_complete_construction(site)
	_dok_pos_active = false


func _find_weakest_wall_idx() -> int:
	# Sprint 21: 세워진(tier>0) 성벽 중 가장 약한 곳 — 미건설 외성 슬롯은 후보에서 제외
	var best_idx := -1
	var best_score := INF
	for i in range(walls.size()):
		var w: Dictionary = walls[i]
		if int(w["tier"]) <= 0:
			continue
		var score := float(int(w["tier"])) * 100.0 + float(w["hp"])
		if score < best_score:
			best_score = score
			best_idx = i
	return best_idx if best_idx != -1 else 0


func trigger_general_impulse(chase_dir: float = 1.0) -> void:
	general["state"] = GeneralState.WARN_IMPULSE
	general["bubble"] = "앞장서겠소!"
	general["state_timer"] = float(balance.get_value("general", "impulse_warn_sec", 2.0))
	general["chase_dir"] = signf(chase_dir) if absf(chase_dir) > 0.01 else 1.0
	general["impulse_triggered"] = true


func _update_general(delta: float) -> void:
	if not general_present:
		return
	var spd := float(balance.get_value("general", "speed", 185.0))
	var dmg := float(balance.get_value("general", "attack_damage", 2.5))
	var atk_range := float(balance.get_value("general", "attack_range", 260.0))
	var atk_cd := float(balance.get_value("general", "attack_cooldown_sec", 0.9))
	if hermit_unlocked:
		dmg *= float(hermit.get("general_damage_mult", 1.6))
		atk_range += float(hermit.get("general_range_bonus", 80.0))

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
		general["attack_timer"] = atk_cd * get_unit_cooldown_mult()
		play_sfx("bow")
		_apply_dokkaebi_damage(target_e, dmg * get_unit_damage_mult(), "archer", -1)


func _rebuild_dok_pos_cache() -> void:
	# Sprint 30: 성능 — _update_units 동안 도깨비 x·비행 여부를 typed 배열로 캐시 (활잡이·무관·건축 등이 매 프레임 전체 도깨비를 딕셔너리로 훑던 비용 제거)
	var n := dokkaebis.size()
	_dok_pos_x.resize(n)
	_dok_pos_fly.resize(n)
	for i in range(n):
		var e: Dictionary = dokkaebis[i]
		_dok_pos_x[i] = float(e["x"])
		_dok_pos_fly[i] = 1 if bool(e.get("flying", false)) else 0
	_dok_pos_count = n
	_dok_pos_dirty = false


func _rebuild_dash_unit_cache() -> void:
	# Sprint 30: 성능 — 돌진 표적 탐색용 (방랑자 제외 · 쓰러진 무관 제외) 유닛 x 캐시
	_dash_unit_x.clear()
	_dash_unit_idx.clear()
	for ui in range(units.size()):
		var u: Dictionary = units[ui]
		var uj := int(u["job"])
		if uj == Job.VAGRANT:
			continue
		if uj == Job.OFFICER and bool(u.get("downed", false)):
			continue
		_dash_unit_x.append(float(u["x"]))
		_dash_unit_idx.append(ui)
	_dash_unit_dirty = false


func _find_closest_dokkaebi(x_pos: float, max_dist: float, include_flying: bool = false) -> int:
	var best_idx := -1
	var best_d := max_dist
	if _dok_pos_active:
		if _dok_pos_dirty or _dok_pos_count != dokkaebis.size():
			_rebuild_dok_pos_cache()
		var n_c := _dok_pos_x.size()
		if include_flying:
			for i in range(n_c):
				var dc := absf(_dok_pos_x[i] - x_pos)
				if dc <= best_d:
					best_d = dc
					best_idx = i
		else:
			for i in range(n_c):
				if _dok_pos_fly[i] != 0:
					continue
				var dc := absf(_dok_pos_x[i] - x_pos)
				if dc <= best_d:
					best_d = dc
					best_idx = i
		return best_idx
	for i in range(dokkaebis.size()):
		var e: Dictionary = dokkaebis[i]
		if bool(e.get("flying", false)) and not include_flying:
			continue
		var d := absf(float(e["x"]) - x_pos)
		if d <= best_d:
			best_d = d
			best_idx = i
	return best_idx


func _variant_damage_mult(variant_id: String, source: String) -> float:
	var vcfg := get_variant_cfg(variant_id)
	match source:
		"tower":
			if bool(vcfg.get("flying", false)):
				return float(vcfg.get("tower_damage_mult", 2.2))
			if variant_id == "thief":
				return float(vcfg.get("tower_damage_mult", 1.2))
			return 1.0
		"fire":
			if variant_id == "brute":
				return float(vcfg.get("fire_damage_mult", 1.75))
			if bool(vcfg.get("flying", false)):
				return float(vcfg.get("fire_damage_mult", 0.6))
			return 1.0
		"archer":
			if bool(vcfg.get("flying", false)):
				return float(vcfg.get("archer_damage_mult", 0.0))
			if variant_id == "thief":
				return float(vcfg.get("archer_damage_mult", 1.0))
			return 1.0
	return 1.0


func _apply_dokkaebi_damage(idx: int, dmg: float, source: String = "unit", attacker_idx: int = -1) -> bool:
	if idx < 0 or idx >= dokkaebis.size():
		return false
	var e: Dictionary = dokkaebis[idx]
	var vid := str(e.get("variant", "normal"))
	var mult := _variant_damage_mult(vid, source)
	if mult <= 0.0:
		return false
	e["hp"] = float(e["hp"]) - dmg * mult
	if float(e["hp"]) > 0.0:
		e["hit_flash_until"] = anim_time + 0.12
	if source == "fire" and vid == "brute":
		e["stagger_timer"] = maxf(float(e.get("stagger_timer", 0.0)), float(get_variant_cfg("brute").get("stagger_sec", 0.7)))
	if float(e["hp"]) <= 0.0:
		if bool(e.get("carrying_jade", false)):
			# 옥을 빼앗아 달아나던 도깨비를 잡으면 옥을 떨어뜨린다 (되찾기 가능)
			dropped_jades.append({"x": float(e["x"]), "age": 0.0, "claimed": false, "from_thief": true})
			add_banner("도깨비가 빼앗아 간 옥을 떨어뜨렸습니다! 가까이 가면 되찾습니다", 2.2)
		var seal_dropped_now := false
		if bool(e.get("carrying_seal", false)):
			e["carrying_seal"] = false
			has_royal_seal = false
			royal_seal_dropped = true
			royal_seal_x = clampf(float(e["x"]), world_min_x + 40.0, world_max_x - 40.0)
			royal_seal_age = 0.0
			seal_carrier_x = royal_seal_x
			seal_alert_timer = maxf(seal_alert_timer, 1.6)
			seal_dropped_now = true
			add_banner("어보를 되찾았습니다! 도깨비가 떨어뜨린 어보로 달려가 주우세요!", 3.0)
			play_sfx("win")
			_spawn_particles("spark", float(e["x"]), 12)
		var stolen_back := int(e.get("stolen_coins", 0))
		var kill_x := float(e["x"])
		var was_join_guard := bool(e.get("join_guard", false))
		dokkaebis.remove_at(idx)
		_dok_pos_dirty = true
		night_dokkaebi_defeated += 1
		total_dokkaebi_defeated += 1
		# Sprint 21: 처치 보상(1 + 훔쳐간 엽전)은 바닥이 아니라 '처치한 활잡이'에게 귀속 — 왕이 다가가면 뱉는다
		var reward := int(balance.get_value("dokkaebi", "kill_coin_reward", 1)) + stolen_back
		var pool_enabled := bool(balance.get_value("night_reward_pool", "enabled", true)) and phase == Phase.NIGHT
		var attr: Dictionary = {"mode": "pool", "unit_idx": -1}
		if pool_enabled:
			_add_night_reward_pool(reward)
		else:
			attr = _attribute_dokkaebi_kill_reward(reward, kill_x, source, attacker_idx)
		night_coins_earned += reward
		if stolen_back > 0:
			if pool_enabled:
				add_banner("도깨비가 훔쳐간 엽전 %d닢 — 밤 보상 풀에 되돌려 놓았습니다" % stolen_back, 2.2)
			elif str(attr.get("mode", "")) == "archer":
				add_banner("도깨비가 훔쳐간 엽전 %d닢 — 활잡이가 되찾아 들고 있습니다 (왕이 다가가면 뱉음)" % stolen_back, 2.2)
			else:
				add_banner("도깨비가 훔쳐간 엽전 %d닢 — 처치 지점에 떨어졌습니다 (도깨비는 줍지 않음)" % stolen_back, 2.2)
		if was_join_guard:
			general_join_enemies = maxi(0, general_join_enemies - 1)
			if general_join_enemies > 0:
				add_banner("장군을 돕는 도깨비를 물리쳤습니다 — 남은 도깨비 %d마리" % general_join_enemies, 2.2)
		var amb_id := str(e.get("ambush_id", ""))
		if amb_id != "":
			_on_ambush_dokkaebi_killed(amb_id)
		if pool_enabled and _is_last_night_dokkaebi_defeated():
			_flush_night_reward_pool("last_kill")
		if seal_dropped_now:
			add_banner("어보를 되찾았습니다! 도깨비가 떨어뜨린 어보로 달려가 주우세요!", 3.0)
		return true
	return false


func _attribute_dokkaebi_kill_reward(amount: int, kill_x: float, source: String, attacker_idx: int) -> Dictionary:
	# Sprint 21: 도깨비 처치 보상 귀속 규칙
	# ① 활잡이 최종 타격 → 그 활잡이에게 귀속 (사냥 보상과 같은 _give_unit_coins · 상한 11 · 초과분은 그 위치에 burst)
	# ② 화차·망루·전초·궁장·영수 등 비활잡이 처치 → 반경 520px 내 가장 가까운 활잡이에게 귀속
	# ③ 귀속할 활잡이가 없으면 처치 지점에 '귀속 엽전'(kind=reward · 도깨비 no_sniff)으로 떨어뜨려 왕이 주워 담는다
	if amount <= 0:
		return {"mode": "none", "unit_idx": -1}
	var target_idx := -1
	if source == "archer" and attacker_idx >= 0 and attacker_idx < units.size():
		var au: Dictionary = units[attacker_idx]
		if int(au["job"]) == Job.ARCHER:
			target_idx = attacker_idx
	if target_idx == -1:
		var rad := float(balance.get_value("dokkaebi", "reward_attribution_radius", 520.0))
		var best_d := rad
		for ui in range(units.size()):
			if int(units[ui]["job"]) != Job.ARCHER:
				continue
			var d := absf(float(units[ui]["x"]) - kill_x)
			if d <= best_d:
				best_d = d
				target_idx = ui
	if target_idx != -1:
		var u: Dictionary = units[target_idx]
		_give_unit_coins(u, amount, float(u["x"]), "reward")
		return {"mode": "archer", "unit_idx": target_idx}
	_spawn_coin_burst(amount, kill_x, 60.0, "reward")
	return {"mode": "ground", "unit_idx": -1}


func _on_wall_collapsed(idx: int) -> void:
	if idx < 0 or idx >= walls.size():
		return
	var w: Dictionary = walls[idx]
	if int(w["tier"]) <= 0 and bool(w.get("collapsed", false)):
		return
	w["collapsed_from_tier"] = int(w["tier"])
	w["tier"] = 0
	w["max_hp"] = 0.0
	w["hp"] = 0.0
	w["coins"] = 0
	w["collapsed"] = true
	w["emergency_work"] = 0.0
	retreat_warning_timer = float(balance.get_value("wall_defense", "collapse_retreat_sec", 8.0))
	emergency_wall_idx = idx
	add_banner("성벽 붕괴! 후퇴선으로 물러나세요 — 목수가 긴급 수리합니다 (%.0f초)" % retreat_warning_timer, 3.8)
	play_sfx("alert")


func _step_thief(e: Dictionary, delta: float, spd: float) -> bool:
	# Sprint 22: 어보도둑 — 0.9초 경고 후 어보를 채 가 귀문으로 도망친다 (체력↓·속도↑·궁수 화살 x0.35 · 잡으면 회수)
	e["attack_timer"] = maxf(0.0, float(e["attack_timer"]) - delta)
	var vcfg := get_variant_cfg("thief")
	var dist := absf(float(e["x"]) - king_x)
	var windup := float(e.get("thief_windup", 0.0))
	if windup > 0.0:
		if dist > float(vcfg.get("steal_escape_dist", 70.0)):
			e["thief_windup"] = 0.0
			e["attack_timer"] = 1.0
			add_banner("어보도둑의 손길을 피했습니다!", 2.0)
			return false
		windup -= delta
		e["thief_windup"] = windup
		if windup <= 0.0:
			if has_royal_seal and not royal_seal_dropped:
				e["thief_windup"] = 0.0
				_dokkaebi_grab_seal(e)
				return false
			else:
				var steal := mini(king_coins, int(vcfg.get("coin_steal", 2)))
				king_coins -= steal
				add_banner("어보도둑이 엽전 %d닢을 훔쳐 달아났습니다!" % steal, 2.5)
				play_sfx("hit")
				_spawn_particles("spark", king_x, 10)
				return true
		return false
	e["x"] = move_toward(float(e["x"]), king_x, spd * delta)
	if absf(float(e["x"]) - king_x) <= 30.0 and float(e["attack_timer"]) <= 0.0:
		e["thief_windup"] = float(e.get("steal_windup_sec", 0.9))
		add_banner("어보도둑이 세자를 붙잡습니다! 움직여서 피하세요!", 2.2)
		play_sfx("thief")
		hit_flash_timer = maxf(hit_flash_timer, 0.12)
	return false


func _step_flyer(e: Dictionary, delta: float, spd: float) -> bool:
	# 날도깨비: 성벽 무시, 백성·활잡이를 노려 도구 탈취 -> 방랑자로 강등
	e["attack_timer"] = maxf(0.0, float(e["attack_timer"]) - delta)
	var best_i := -1
	var best_d := INF
	for ui in range(units.size()):
		if int(units[ui]["job"]) == Job.VAGRANT:
			continue
		if int(units[ui]["job"]) == Job.OFFICER and bool(units[ui].get("downed", false)):
			# Sprint 28 (24번): 쓰러져 누운 무관은 날도깨비의 표적이 아니다
			continue
		var ud := absf(float(units[ui]["x"]) - float(e["x"]))
		if ud < best_d:
			best_d = ud
			best_i = ui
	if best_i == -1:
		# 노릴 백성이 없으면 세자를 직접 노린다
		e["x"] = move_toward(float(e["x"]), king_x, spd * delta)
		if absf(float(e["x"]) - king_x) < 28.0 and float(e["attack_timer"]) <= 0.0:
			e["attack_timer"] = 1.1
			damage_king("flyer")
		return false
	var ux := float(units[best_i]["x"])
	e["x"] = move_toward(float(e["x"]), ux, spd * delta)
	if absf(float(e["x"]) - ux) <= 24.0 and float(e["attack_timer"]) <= 0.0:
		var old_job := int(units[best_i]["job"])
		_dokkaebi_hit_unit(best_i, e, true)
		if old_job == Job.PEASANT:
			# 날도깨비는 떨어진 엽전을 채가 날아간다
			for di2 in range(dropped_coins.size() - 1, -1, -1):
				if int(dropped_coins[di2].get("cid", -1)) == coin_seq:
					dropped_coins.remove_at(di2)
					break
		return true
	return false


func _dokkaebi_hit_unit(ui: int, e: Dictionary, flying: bool = false) -> void:
	# Sprint 18: 주민 피격 — ① 도구를 떨어뜨려 무장 해제(백성) ② 다시 맞으면 엽전을 떨어뜨리며 무직(방랑자)
	if ui < 0 or ui >= units.size():
		return
	var u: Dictionary = units[ui]
	u["hit_flash_until"] = anim_time + 0.12
	var job := int(u["job"])
	var ux := float(u["x"])
	var retreat_sec := float(balance.get_value("bribe", "retreat_sec", 6.0))
	if job == Job.OFFICER:
		# Sprint 26 (19번): 무관은 도구를 한 번에 빼앗기지 않고 HP로 버틴다 (내구도)
		_officer_take_hit(ui, e)
		return
	if job in [Job.ARCHER, Job.BUILDER, Job.FARMER]:
		u["job"] = Job.PEASANT
		_dash_unit_dirty = true
		u["attack_timer"] = 0.0
		u["work_timer"] = 2.0
		if job == Job.ARCHER:
			# Sprint 27 (22번): 전투 중 강등된 활잡이의 슬롯은 비워 둔다 — 생존자는 이동하지 않음
			u["archer_slot_side"] = SLOT_UNASSIGNED
			u["archer_slot_index"] = 0
			u["archer_slot_x"] = 0.0
			u["archer_slot_depth"] = 0.0
		tools_stolen += 1
		tools_lost_events += 1
		job_loss_flash_timer = 2.0
		_spawn_particles("hit", ux, 8)
		play_sfx("hit")
		_add_float_text("%s 도구 상실!" % _job_label(job), ux, Color(1.0, 0.66, 0.30))
		add_banner("도깨비가 %s의 도구를 빼앗아 달아납니다! (백성으로 전락 — 다시 전직 필요)" % _job_label(job), 3.0)
		if not flying:
			e["bribed"] = true
			e["bribe_state"] = "retreat"
			e["bribe_cid"] = -1
			e["bribe_satisfy"] = true
			e["retreat_timer"] = retreat_sec
			e["carried_tool"] = _job_label(job)
			e["dash_state"] = ""
	elif job == Job.PEASANT:
		u["job"] = Job.VAGRANT
		_dash_unit_dirty = true
		u["home_x"] = 0.0
		u["carry_coins"] = 0
		var cid2 := _spawn_single_coin(ux, 36.0 * float(e.get("dash_dir", 1.0)), "hit", 26.0)
		vagrant_demote_events += 1
		job_loss_flash_timer = 2.0
		_spawn_particles("hit", ux, 8)
		play_sfx("hit")
		_add_float_text("방랑자로!", ux, Color(1.0, 0.46, 0.42))
		add_banner("도깨비에게 맞은 백성이 엽전을 떨어뜨리며 무직(방랑자)이 되었습니다!", 2.6)
		if not flying:
			e["bribed"] = true
			e["bribe_state"] = "to_coin"
			e["bribe_x"] = ux
			e["bribe_cid"] = cid2
			e["bribe_satisfy"] = true
			e["retreat_timer"] = retreat_sec
			e["dash_state"] = ""


func _job_label(job: int) -> String:
	match job:
		Job.PEASANT: return "백성"
		Job.ARCHER: return "활잡이"
		Job.BUILDER: return "목수"
		Job.FARMER: return "농민"
		Job.OFFICER: return "무관"
	return "방랑자"


func _brute_throw_rock(e: Dictionary, vcfg: Dictionary) -> void:
	var rng := float(vcfg.get("rock_range", 380.0))
	var target_wall := -1
	var best_d := rng
	for wi in range(walls.size()):
		var w: Dictionary = walls[wi]
		if int(w["tier"]) > 0 and float(w["hp"]) > 0.0:
			var dd := absf(float(w["x"]) - float(e["x"]))
			if dd <= best_d:
				best_d = dd
				target_wall = wi
	if target_wall != -1:
		var wx := float(walls[target_wall]["x"])
		_add_fx("rock", float(e["x"]), wx, 0.5)
		play_sfx("cannon")
		walls[target_wall]["hp"] = maxf(0.0, float(walls[target_wall]["hp"]) - float(vcfg.get("rock_damage", 12.0)))
		_spawn_particles("hit", wx, 8)
		if float(walls[target_wall]["hp"]) <= 0.0:
			_on_wall_collapsed(target_wall)
		return
	for tw in towers:
		if int(tw["tier"]) > 0 and absf(float(tw["x"]) - float(e["x"])) <= rng:
			tw["disrupted_timer"] = float(vcfg.get("tower_disrupt_sec", 3.0))
			_add_fx("rock", float(e["x"]), float(tw["x"]), 0.5)
			play_sfx("hit")
			_spawn_particles("hit", float(tw["x"]), 6)
			add_banner("거대 도깨비의 바위! 망루가 잠시 멈췄습니다", 2.2)
			return


func _brute_summon(e: Dictionary, vcfg: Dictionary) -> void:
	var cap := int(vcfg.get("summon_cap", 36))
	if dokkaebis.size() >= cap:
		return
	var cnt := int(vcfg.get("summon_count", 2))
	var svid := str(vcfg.get("summon_variant", "swift"))
	var summoned := 0
	for k in range(cnt):
		if dokkaebis.size() >= cap:
			break
		var off := 28.0 * float(k + 1) * (-1.0 if k % 2 == 0 else 1.0)
		_spawn_dokkaebi(int(e.get("side", 1)), svid)
		var ne: Dictionary = dokkaebis[dokkaebis.size() - 1]
		ne["x"] = clampf(float(e["x"]) + off, world_min_x + 60.0, world_max_x - 60.0)
		ne["attack_timer"] = 0.3
		night_dokkaebi_spawned += 1
		summoned += 1
	if summoned > 0 and not brute_summon_warned:
		brute_summon_warned = true
		add_banner("거대 도깨비가 잡귀를 소환합니다!", 2.2)
	_spawn_particles("hit", float(e["x"]), 6)


func _update_bribed_dokkaebi(i: int, e: Dictionary, delta: float, base_spd: float) -> bool:
	# Sprint 18: 떨어진 엽전을 주우러 가 주우면 만족하고 돌아간다 (미끼·피격 드랍·주민 드랍 모두 동일)
	var spd := base_spd * float(e.get("speed_mult", 1.0)) * float(balance.get_value("bribe", "retreat_speed_mult", 1.15))
	if str(e.get("bribe_state", "")) == "to_coin":
		var cid := int(e.get("bribe_cid", -1))
		var coin_x := float(e.get("bribe_x", e["x"]))
		var coin_idx := -1
		if cid >= 0:
			for ci in range(dropped_coins.size()):
				if int(dropped_coins[ci].get("cid", -1)) == cid and not bool(dropped_coins[ci].get("claimed", false)):
					coin_idx = ci
					coin_x = float(dropped_coins[ci]["x"])
					break
			if coin_idx == -1:
				# 엽전이 이미 사라졌다(세자가 줍거나 다른 도깨비가 채감) — 공격 복귀
				e["bribed"] = false
				e["bribe_state"] = ""
				e["bribe_cid"] = -1
				e["dash_cd_timer"] = 0.6
				return false
		e["x"] = move_toward(float(e["x"]), coin_x, spd * 1.1 * delta)
		if absf(float(e["x"]) - coin_x) <= 14.0:
			if coin_idx != -1:
				dropped_coins.remove_at(coin_idx)
				e["stolen_coins"] = int(e.get("stolen_coins", 0)) + 1
				_spawn_particles("coin", float(e["x"]), 4)
				play_sfx("coin")
			if bool(e.get("bribe_satisfy", true)):
				e["bribe_state"] = "retreat"
				e["retreat_timer"] = float(balance.get_value("bribe", "retreat_sec", 6.0))
			else:
				e["bribed"] = false
				e["bribe_state"] = ""
				e["bribe_cid"] = -1
				e["dash_cd_timer"] = 0.8
		return false
	e["retreat_timer"] = float(e.get("retreat_timer", 0.0)) - delta
	var dir_out := -1.0 if float(e["x"]) < 0.0 else 1.0
	e["x"] = float(e["x"]) + dir_out * spd * delta
	if float(e["retreat_timer"]) <= 0.0 or absf(float(e["x"])) > absf(left_portal_x) + 40.0:
		dokkaebis.remove_at(i)
		return true
	return false


func _count_wave_dokkaebis() -> int:
	# Sprint 17: 수비 도깨비(작은 귀문 수호)는 밤 웨이브 종료 판정에서 제외
	var c := 0
	for e in dokkaebis:
		if str(e.get("role", "")) != "gate_guard":
			c += 1
	return c


func _update_dokkaebis(delta: float) -> void:
	_rebuild_officer_unit_indices()
	_dash_unit_dirty = true
	_rebuild_dash_unit_cache()
	var base_dmg := float(balance.get_value("dokkaebi", "attack_damage", 6))
	var base_cd := float(balance.get_value("dokkaebi", "attack_cooldown_sec", 1.1))
	var base_spd := get_dokkaebi_speed()
	# Sprint 30: 성능 — 프레임 상수를 루프 밖으로 (도깨비마다 balance 조회·딕셔너리 파싱 반복 제거)
	var wall_day_scale_f := 1.0 + float(maxi(0, day - 1)) * float(balance.get_value("dokkaebi", "wall_damage_per_day", 0.06))
	var loot_r_f := float(balance.get_value("dokkaebi", "loot_sniff_range", 150.0))
	var bait_chance_f := float(balance.get_value("dokkaebi", "bait_satisfy_chance", 0.75))
	var aggro_radius_f := float(balance.get_value("officer", "aggro_radius", 240.0))
	var seal_drop_r_f := float(_seal_cfg().get("drop_pickup_radius", 28.0))
	var dash_cfg_f: Dictionary = {}
	var dcfg_v0: Variant = balance.data.get("dokkaebi", {})
	if dcfg_v0 is Dictionary and (dcfg_v0 as Dictionary).get("dash", {}) is Dictionary:
		dash_cfg_f = (dcfg_v0 as Dictionary).get("dash", {})
	var dash_trigger_f := float(dash_cfg_f.get("trigger_range", 150.0))
	var dash_windup_f := float(dash_cfg_f.get("windup_sec", 0.5))
	var dash_speed_default_f := float(dash_cfg_f.get("speed_mult", 2.4))
	var dash_cd_f := float(dash_cfg_f.get("cooldown_sec", 2.4))
	var dash_dist_f := float(dash_cfg_f.get("distance", 120.0))
	var dash_hit_r_f := float(dash_cfg_f.get("hit_radius", 28.0))
	var dash_unit_r_f := float(dash_cfg_f.get("unit_hit_radius", 26.0))

	for i in range(dokkaebis.size() - 1, -1, -1):
		var e: Dictionary = dokkaebis[i]
		var vid := str(e.get("variant", "normal"))
		var vcfg := get_variant_cfg(vid)
		if str(e.get("role", "")) == "gate_guard":
			_update_gate_guard(e, delta, base_spd)
			if float(e["hp"]) <= 0.0:
				dokkaebis.remove_at(i)
			continue
		if bool(e.get("bribed", false)):
			_update_bribed_dokkaebi(i, e, delta, base_spd)
			continue
		if float(e.get("stagger_timer", 0.0)) > 0.0:
			e["stagger_timer"] = maxf(0.0, float(e["stagger_timer"]) - delta)
			continue
		# Sprint 14: 숲이 적 접근을 늦추는 완충 + 일차에 따른 성벽 피해 증가
		# Sprint 16 (seq 88): 살아 있는 나무의 감속 범위 안이면 지상 이동 x0.85(비중첩, 범위 밖 즉시 복귀). 날도깨비(flying)는 아래에서 spd를 그대로 사용해 제외된다.
		var cd := base_cd * float(e.get("cd_mult", 1.0))
		var spd := base_spd * float(e.get("speed_mult", 1.0))
		var tree_slow := get_tree_slow_mult_at(float(e["x"]))
		var ground_spd := spd * tree_slow * get_jangseung_slow_mult_at(float(e["x"]))
		var wall_day_scale := wall_day_scale_f
		var dmg := base_dmg * float(e.get("damage_mult", 1.0))
		var wall_dmg := dmg * float(e.get("wall_damage_mult", 1.0)) * wall_day_scale
		e["attack_timer"] = maxf(0.0, float(e["attack_timer"]) - delta)
		if bool(e.get("carrying_seal", false)):
			_step_seal_carrier(e, delta, spd)
			if is_game_over:
				return
			continue
		if vid == "thief":
			if _step_thief(e, delta, spd):
				dokkaebis.remove_at(i)
			continue
		if bool(e.get("flying", false)):
			if _step_flyer(e, delta, spd):
				dokkaebis.remove_at(i)
			continue
		if vid == "brute":
			e["rock_timer"] = float(e.get("rock_timer", 5.0)) - delta
			e["summon_timer"] = float(e.get("summon_timer", 10.0)) - delta
			if float(e["rock_timer"]) <= 0.0:
				e["rock_timer"] = float(vcfg.get("rock_interval_sec", 5.0))
				_brute_throw_rock(e, vcfg)
			if float(e["summon_timer"]) <= 0.0:
				e["summon_timer"] = float(vcfg.get("summon_interval_sec", 10.0))
				_brute_summon(e, vcfg)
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
					_on_wall_collapsed(blocked_wall)
			continue

		# Sprint 18: 떨어진 엽전 줍기 — 미끼·피격 드랍·주민 드랍 엽전을 보면 주우러 가고, 주우면 대개 만족하고 돌아간다
		if not royal_seal_dropped and str(e.get("dash_state", "")) == "":
			var loot_r := loot_r_f
			var best_c := -1
			var best_cd := loot_r
			for ci2 in range(dropped_coins.size()):
				var cc: Dictionary = dropped_coins[ci2]
				if cc.get("claimed", false) or bool(cc.get("no_sniff", false)):
					continue
				var dd2 := absf(float(cc["x"]) - float(e["x"]))
				if dd2 <= best_cd:
					best_cd = dd2
					best_c = ci2
			if best_c != -1:
				var coin2: Dictionary = dropped_coins[best_c]
				e["bribed"] = true
				e["bribe_state"] = "to_coin"
				e["bribe_x"] = float(coin2["x"])
				e["bribe_cid"] = int(coin2.get("cid", -1))
				e["bribe_satisfy"] = randf() < bait_chance_f
				continue

		# Sprint 18: 돌진 공격 — 가까이 오면 짧은 예비 동작 → 빠른 돌진 → 피격 시 엽전이 튀어 흩어진다
		var dash_trigger := dash_trigger_f
		var dash_windup := dash_windup_f * float(vcfg.get("dash_windup_mult", 1.0))
		var dash_speed_mult := float(vcfg.get("dash_speed_mult", dash_speed_default_f))
		var dash_cd := dash_cd_f * float(vcfg.get("dash_cooldown_mult", 1.0))
		var dash_dist := dash_dist_f
		var dash_hit_r := dash_hit_r_f
		var dash_unit_r := dash_unit_r_f
		e["dash_cd_timer"] = maxf(0.0, float(e.get("dash_cd_timer", 0.0)) - delta)
		var dstate := str(e.get("dash_state", ""))
		if dstate == "windup":
			e["dash_timer"] = float(e.get("dash_timer", 0.0)) - delta
			if float(e["dash_timer"]) <= 0.0:
				e["dash_state"] = "dash"
				e["dash_timer"] = dash_dist
				_spawn_particles("hit", float(e["x"]), 4)
			continue
		if dstate == "dash":
			var step_d := spd * dash_speed_mult * delta
			var dir_d := float(e.get("dash_dir", 1.0))
			var nex := clampf(float(e["x"]) + dir_d * step_d, world_min_x + 40.0, world_max_x - 40.0)
			e["x"] = nex
			e["dash_timer"] = float(e["dash_timer"]) - step_d
			if str(e.get("dash_target", "king")) == "king":
				if not royal_seal_dropped and absf(nex - king_x) <= dash_hit_r:
					e["dash_state"] = ""
					e["dash_cd_timer"] = dash_cd
					e["attack_timer"] = cd
					damage_king(vid)
					continue
			else:
				var dui := int(e.get("dash_unit_idx", -1))
				if dui >= 0 and dui < units.size() and int(units[dui]["job"]) != Job.VAGRANT and absf(float(units[dui]["x"]) - nex) <= dash_unit_r:
					e["dash_state"] = ""
					e["dash_cd_timer"] = dash_cd
					e["attack_timer"] = cd
					_dokkaebi_hit_unit(dui, e)
					continue
			if float(e["dash_timer"]) <= 0.0:
				e["dash_state"] = ""
				e["dash_cd_timer"] = dash_cd
			continue
		if float(e.get("dash_cd_timer", 0.0)) <= 0.0 and not royal_seal_dropped:
			var dtarget_kind := ""
			var dtarget_unit := -1
			var ddir := 0.0
			var kd := absf(king_x - float(e["x"]))
			if kd <= dash_trigger:
				dtarget_kind = "king"
				ddir = signf(king_x - float(e["x"])) if kd > 0.5 else 1.0
			else:
				var bu := -1
				var bd := dash_trigger
				var taunt_d := _find_taunting_officer(float(e["x"]), dash_trigger)
				if taunt_d != -1:
					# Sprint 26 (19번): 몸빵 중인 무관에게 우선 돌진
					bu = taunt_d
					bd = absf(float(units[taunt_d]["x"]) - float(e["x"]))
				else:
					# Sprint 30: 성능 — 도깨비마다 전체 백성을 훑던 돌진 표적 탐색을 프레임 캐시 순회로 (같은 순서·같은 결과)
					if _dash_unit_dirty:
						_rebuild_dash_unit_cache()
					var ex_d := float(e["x"])
					for k2 in range(_dash_unit_x.size()):
						var ud2 := absf(_dash_unit_x[k2] - ex_d)
						if ud2 <= bd:
							bd = ud2
							bu = _dash_unit_idx[k2]
				if bu != -1:
					dtarget_kind = "unit"
					dtarget_unit = bu
					ddir = signf(float(units[bu]["x"]) - float(e["x"])) if bd > 0.5 else 1.0
			if dtarget_kind != "":
				var target_px := king_x if dtarget_kind == "king" else float(units[dtarget_unit]["x"])
				if _is_wall_between_x(float(e["x"]), target_px):
					# Sprint 26: 성벽을 사이에 둔 돌진 금지 — 성벽 안쪽의 무관·세자를 벽 너머로 덮치지 못한다
					dtarget_kind = ""
			if dtarget_kind != "":
				e["dash_state"] = "windup"
				e["dash_timer"] = dash_windup
				e["dash_dir"] = ddir
				e["dash_target"] = dtarget_kind
				e["dash_unit_idx"] = dtarget_unit
				play_sfx("hit")
				continue

		var target_x := royal_seal_x if royal_seal_dropped else king_x
		# Sprint 26 (19번): 몸빵 중인 무관이 가까우면 도깨비가 그 무관에게 어그로를 끌린다
		if not royal_seal_dropped:
			var taunt_ui := _find_taunting_officer(float(e["x"]), aggro_radius_f)
			if taunt_ui != -1:
				var tox := float(units[taunt_ui]["x"])
				if absf(float(e["x"]) - tox) > 30.0:
					e["x"] = move_toward(float(e["x"]), tox, ground_spd * delta)
				elif float(e["attack_timer"]) <= 0.0:
					e["attack_timer"] = cd
					_officer_take_hit(taunt_ui, e)
				continue
		e["x"] = move_toward(float(e["x"]), target_x, ground_spd * delta)

		if royal_seal_dropped and absf(float(e["x"]) - royal_seal_x) < seal_drop_r_f:
			_dokkaebi_grab_seal(e)
			continue

		# Sprint 32 (41번): 지나가는 지상 도깨비가 바로 곁의 거주민(방랑자 제외)을 그냥 지나치지 않고 근접 공격한다
		# (기존엔 돌진 쿨다운에만 의존해 150px 밖/쿨다운 중에는 곁의 주민을 전혀 때리지 않았다)
		if float(e["attack_timer"]) <= 0.0:
			var melee_ui := _melee_unit_target_cached(float(e["x"]), 30.0)
			if melee_ui != -1:
				e["attack_timer"] = cd
				_dokkaebi_hit_unit(melee_ui, e)
				continue

		if absf(float(e["x"]) - king_x) < 28.0 and float(e["attack_timer"]) <= 0.0:
			e["attack_timer"] = cd
			damage_king(vid)


func damage_king(variant_id: String = "") -> void:
	# Sprint 18: 엽전 = 체력 — 피격 무적 시간 없음(원작 동일). 같은 도깨비의 공격 쿨다운(attack_cooldown_sec)으로만 제한
	if is_game_over:
		return
	hit_flash_timer = 0.35
	shake_timer = 0.32
	play_sfx("hit")
	king_hit_count += 1
	if has_protection_talisman:
		has_protection_talisman = false
		return
	# 피격 시 옥을 떨어뜨린다 — 바닥에서 되찾거나 도깨비에게 빼앗길 수 있다
	var drop_jades := int(balance.get_value("pouch", "hit_drop_jades", 1))
	if king_jades > 0 and drop_jades > 0:
		var jn := mini(king_jades, drop_jades)
		king_jades -= jn
		for ji in range(jn):
			dropped_jades.append({"x": king_x + float(ji) * 14.0 - 7.0, "age": 0.0, "claimed": false})
		_spawn_particles("spark", king_x, 5)
	if king_coins > 0:
		var vcfg: Dictionary = get_variant_cfg(variant_id) if variant_id != "" else {}
		var drop_cnt := int(vcfg.get("hit_drop_coins", balance.get_value("king", "hit_drop_fallback", 2)))
		drop_cnt = mini(king_coins, maxi(0, drop_cnt))
		if drop_cnt > 0:
			king_coins -= drop_cnt
			# 엽전이 물리적으로 사방으로 튀어 떨어진다 (강한 개체일수록 더 많이)
			_spawn_coin_burst(drop_cnt, king_x - king_facing * 8.0, 70.0, "hit")
			_spawn_particles("hit", king_x, 8)
			add_banner("피격! 엽전 %d닢이 튀어 흩어집니다 — 도깨비가 줍기 전에 되찾으세요!" % drop_cnt, 1.8)
	elif has_royal_seal:
		has_royal_seal = false
		royal_seal_dropped = true
		# 어보는 세자 앞(바라보는 쪽) 70px 밖으로 튀어 떨어진다 — 0.5초 동안은 자동으로 되줍지 못하므로 달려가 주워야 한다
		royal_seal_x = clampf(king_x - king_facing * 70.0, world_min_x + 40.0, world_max_x - 40.0)
		royal_seal_age = 0.0
		_trigger_seal_drop_alert(royal_seal_x, "엽전이 없어 어보가 떨어졌습니다! 달려가 다시 주우세요 — 도깨비가 귀문까지 가져가면 패배!")
		_add_float_text("어보 낙하!", royal_seal_x, Color(1.0, 0.86, 0.36))
		_autosave("royal_seal_dropped")
	else:
		_trigger_game_over("어보를 잃은 상태에서 다시 피격당했습니다.", "seal")


func _trigger_game_over(reason: String, kind: String = "") -> void:
	if is_game_over:
		return
	is_game_over = true
	game_over_reason = reason
	if kind == "":
		if reason.contains("마을 붕괴"):
			kind = "collapse"
		elif reason.contains("어보") or reason.contains("귀문"):
			kind = "seal"
		else:
			kind = "seal"
	game_over_kind = kind
	game_over_triggered.emit(day, reason)
	play_sfx("lose")
	_show_result_overlay(false)


func get_game_over_title() -> String:
	match game_over_kind:
		"collapse":
			return "게임 오버 — 마을 붕괴"
		"seal":
			return "게임 오버 — 어보를 빼앗겼습니다"
	return "게임 오버"


# =========================================================
# Sprint 22: 어보 탈취 연출(경고·추격·귀문 카운트다운) · 도둑 밸런스 · 마을 붕괴
# =========================================================
func _seal_cfg() -> Dictionary:
	var v: Variant = balance.data.get("seal_theft", {})
	return v if v is Dictionary else {}


func _trigger_seal_drop_alert(at_x: float, banner_text: String) -> void:
	var scfg := _seal_cfg()
	seal_alert_timer = maxf(seal_alert_timer, float(scfg.get("alert_sec", 2.4)))
	seal_slowmo_timer = maxf(seal_slowmo_timer, float(scfg.get("slowmo_sec", 0.35)))
	seal_slowmo_scale = float(scfg.get("slowmo_scale", 0.3))
	shake_timer = maxf(shake_timer, float(scfg.get("shake_sec", 0.55)))
	seal_carrier_x = at_x
	add_banner(banner_text, 3.6)
	play_sfx("seal_drop")
	_spawn_particles("spark", at_x, 10)


func _find_seal_carrier() -> Dictionary:
	for e in dokkaebis:
		if bool(e.get("carrying_seal", false)):
			return e
	return {}


func _seal_escape_gate_x(e: Dictionary) -> float:
	var side := int(e.get("side", 1))
	if side == 0:
		side = -1 if float(e.get("x", 0.0)) < 0.0 else 1
	if str(e.get("from_gate", "")) == "small":
		var sg := get_small_gate(side)
		if not sg.is_empty() and not bool(sg.get("destroyed", false)):
			return float(sg["x"])
	return left_portal_x if side < 0 else right_portal_x


func _seal_escape_speed_for(e: Dictionary) -> float:
	var vcfg := get_variant_cfg(str(e.get("variant", "normal")))
	var spd := get_dokkaebi_speed() * float(vcfg.get("speed_mult", 1.0)) * float(_seal_cfg().get("escape_speed_mult", 1.1))
	if seal_track_timer > 0.0:
		# 해태 '도깨비불': 어보를 든 도깨비의 도주 속도를 늦춰 추격을 돕는다
		spd *= float(_mount_cfg("haetae").get("seal_track_slow_mult", 0.65))
	return spd


func _dokkaebi_grab_seal(e: Dictionary) -> void:
	var scfg := _seal_cfg()
	royal_seal_dropped = false
	royal_seal_age = 0.0
	has_royal_seal = false
	e["carrying_seal"] = true
	e["seal_escape_gate_x"] = _seal_escape_gate_x(e)
	e["seal_escape_total_dist"] = maxf(1.0, absf(float(e["seal_escape_gate_x"]) - float(e["x"])))
	e["seal_bait_pause"] = 0.0
	e["seal_escape_speed"] = _seal_escape_speed_for(e)
	e["thief_windup"] = 0.0
	e["dash_state"] = ""
	seal_carrier_x = float(e["x"])
	seal_stolen_time = 0.0
	seal_alert_timer = maxf(seal_alert_timer, float(scfg.get("alert_sec", 2.4)))
	seal_slowmo_timer = maxf(seal_slowmo_timer, float(scfg.get("slowmo_sec", 0.35)))
	seal_slowmo_scale = float(scfg.get("slowmo_scale", 0.3))
	shake_timer = maxf(shake_timer, float(scfg.get("shake_sec", 0.55)))
	add_banner("%s가 어보를 채 가 귀문으로 달아납니다! 귀문까지 %.1f초 — 잡아서 되찾으세요!" % [str(e.get("label", "도깨비")), get_seal_escape_time_left()], 4.0)
	play_sfx("seal_stolen")
	_spawn_particles("spark", float(e["x"]), 14)


func _step_seal_carrier(e: Dictionary, delta: float, spd: float) -> void:
	var scfg := _seal_cfg()
	seal_stolen_time += delta
	seal_carrier_x = float(e["x"])
	if float(e.get("seal_bait_pause", 0.0)) > 0.0:
		e["seal_bait_pause"] = maxf(0.0, float(e["seal_bait_pause"]) - delta)
		return
	var esc_spd := spd * float(scfg.get("escape_speed_mult", 1.1))
	e["seal_escape_speed"] = esc_spd
	# 엽전 미끼: 세자가 던진 엽전(bait)이 근처에 있으면 먼저 줍고 멈칫한다 (어보도둑 포함)
	var bait_r := float(scfg.get("bait_radius", 240.0))
	var best_i := -1
	var best_d := bait_r
	for bi in range(dropped_coins.size()):
		var bc: Dictionary = dropped_coins[bi]
		if bool(bc.get("claimed", false)) or str(bc.get("kind", "bait")) != "bait":
			continue
		var bd := absf(float(bc["x"]) - float(e["x"]))
		if bd <= best_d:
			best_d = bd
			best_i = bi
	if best_i != -1:
		var bx := float(dropped_coins[best_i]["x"])
		e["x"] = move_toward(float(e["x"]), bx, esc_spd * 0.9 * delta)
		seal_carrier_x = float(e["x"])
		if absf(float(e["x"]) - bx) <= 16.0:
			dropped_coins.remove_at(best_i)
			e["seal_bait_pause"] = float(scfg.get("bait_stall_sec", 1.4))
			add_banner("엽전 미끼에 멈칫! 도깨비가 엽전을 줍는 사이 되찾을 틈이 생겼습니다 (%.1f초)" % float(e["seal_bait_pause"]), 2.2)
			play_sfx("coin")
			_spawn_particles("coin", float(e["x"]), 5)
		return
	var gate_x := float(e.get("seal_escape_gate_x", _seal_escape_gate_x(e)))
	e["x"] = move_toward(float(e["x"]), gate_x, esc_spd * delta)
	seal_carrier_x = float(e["x"])
	if absf(float(e["x"]) - gate_x) <= float(scfg.get("gate_radius", 36.0)):
		_trigger_game_over("도깨비가 어보를 귀문까지 가져갔습니다.", "seal")
		return


func get_seal_carrier_x() -> float:
	var c := _find_seal_carrier()
	if not c.is_empty():
		return float(c.get("x", seal_carrier_x))
	return seal_carrier_x


func get_seal_escape_time_left() -> float:
	var c := _find_seal_carrier()
	if c.is_empty():
		return 0.0
	var spd := maxf(1.0, float(c.get("seal_escape_speed", _seal_escape_speed_for(c))))
	var gate_x := float(c.get("seal_escape_gate_x", _seal_escape_gate_x(c)))
	return absf(gate_x - float(c["x"])) / spd


func get_seal_gate_distance() -> float:
	var c := _find_seal_carrier()
	if c.is_empty():
		return 0.0
	var gate_x := float(c.get("seal_escape_gate_x", _seal_escape_gate_x(c)))
	return absf(gate_x - float(c["x"]))


func get_seal_chase_distance() -> float:
	var c := _find_seal_carrier()
	if not c.is_empty():
		return absf(king_x - float(c["x"]))
	return absf(king_x - royal_seal_x)


func get_seal_alert_text() -> String:
	if is_game_over:
		return ""
	var c := _find_seal_carrier()
	if not c.is_empty():
		var cx := float(c["x"])
		var dir_txt := "◀ 왼쪽" if cx < king_x else "▶ 오른쪽"
		return "어보 탈취! %s → 귀문까지 %.1f초 · 추격 거리 %dpx %s · 엽전 미끼로 시간을 버세요" % [
			str(c.get("label", "도깨비")), get_seal_escape_time_left(), int(get_seal_chase_distance()), dir_txt
		]
	if royal_seal_dropped:
		var dir_txt2 := "◀ 왼쪽" if royal_seal_x < king_x else "▶ 오른쪽"
		return "어보가 떨어졌습니다! 달려가 되찾으세요 (거리 %dpx %s) — 도깨비가 줍고 귀문까지 가져가면 패배" % [int(absf(king_x - royal_seal_x)), dir_txt2]
	return ""


func _add_float_text(text: String, x_pos: float, color: Color = Color(1.0, 0.9, 0.6)) -> void:
	float_texts.append({"text": text, "x": x_pos, "y": ground_y - 64.0, "age": 0.0, "life": 1.6, "color": color})


func _trigger_victory() -> void:
	if is_victory:
		return
	is_victory = true
	post_victory_explore = false
	if not cleared_regions.has(region_idx):
		cleared_regions.append(region_idx)
	game_over_triggered.emit(day, "victory")
	play_sfx("win")
	_show_result_overlay(true)
	_autosave("region_cleared_%d" % region_idx)


func _enter_night() -> void:
	# Sprint 27 (22·23번): 웨이브 시작 전(첫 출현 2초 전) 안전한 시점 — 방어선 슬롯을 이번 밤 기준으로 확정한다
	rebalance_archer_slots()
	rebalance_officer_slots()
	phase = Phase.NIGHT
	phase_timer = night_duration
	# Sprint 34A: 해질녘 귀가 타임아웃 클램프 — 아직 밖에 있는 농민·목수를 안전 구역으로 정렬, 시간 신호 초기화
	dusk_homing_today = true
	_enforce_dusk_shelter()
	rooster_crowed_tonight = false
	owl_schedule_active = false
	owl_active = false
	owl_elapsed = 0.0
	owl_env = 0.0
	tonight_wave_plan.clear()
	wave_spawn_index = 0
	if is_region_cleared():
		wave_spawn_queue = 0
	else:
		tonight_wave_plan = _build_tonight_wave_plan(day)
		wave_spawn_queue = tonight_wave_plan.size()
	# Sprint 20: 첫 출현 타이밍 — 해가 진 뒤 정비할 틈을 주는 first_spawn_delay_sec(2.0초, 기존 0.5초)
	wave_spawn_timer = float(balance.get_value("wave_scaling", "first_spawn_delay_sec", 2.0))
	night_dokkaebi_spawned = 0
	night_dokkaebi_defeated = 0
	night_coins_earned = 0
	night_reward_pool = 0
	_build_brute_spawn_queue()
	brute_warned_tonight = false
	thief_warned_tonight = false
	flyer_warned_tonight = false
	thief_spawned_tonight = 0
	brute_summon_warned = false
	exposure_timer = float(balance.get_value("night_exposure", "spawn_interval_sec", 6.0))
	exposure_warned = false
	general["impulse_triggered"] = false
	if is_blood_moon_night():
		add_banner("붉은 달이 떴습니다! 강화된 도깨비 웨이브!", 3.5)
	elif has_sapsal and not tonight_wave_plan.is_empty():
		add_banner(get_sapsal_warning(), 4.5)
		play_sfx("bark")
		_spawn_particles("spark", king_x, 8)
	phase_changed.emit(phase, day)
	play_sfx("gong_night")
	# Sprint 17: 1차 작은 귀문 미션은 낮 한정 — 밤에는 공략 해제
	if squad_target_small_side != 0:
		squad_target_small_side = 0
		squad_order_active = false
	if day == get_big_gate_activation_day():
		var act_day := get_big_gate_activation_day()
		var alive_small := 0
		for g in small_gates:
			if not bool(g.get("destroyed", false)):
				alive_small += 1
		if alive_small > 0:
			add_banner("큰 귀문이 열렸습니다! 남은 작은 귀문 %d곳 방향은 두 귀문에서 동시에 도깨비가 쏟아집니다" % alive_small, 4.2)
		else:
			add_banner("큰 귀문이 열렸습니다 — 작은 귀문 2곳은 봉쇄해 두었으니 큰 귀문에서만 옵니다", 4.2)
		play_sfx("alert")
		_autosave("big_gate_activated_d%d" % act_day)
	if not is_headless_test:
		_ensure_small_gate_guards()
	_autosave("night_start_d%d" % day)


func _enter_dawn_summary() -> void:
	phase = Phase.DAWN_SUMMARY
	phase_timer = dawn_summary_sec
	# Sprint 34A: 밤이 일찍 끝난 경우에도 닭 울음은 하루 1회 — 새벽 시작 직전에 아직 안 울렸으면 지금 울린다
	if not rooster_crowed_tonight:
		_trigger_rooster()
	owl_schedule_active = false
	owl_active = false
	owl_elapsed = 0.0
	owl_env = 0.0
	if owl_player != null:
		owl_player.stop()
	var pool_paid := _flush_night_reward_pool("night_end")
	brute_spawn_queue.clear()
	brute_spawn_index = 0
	var extra_txt := ""
	if pool_paid > 0:
		extra_txt += " | 밤 보상 풀 +%d엽전(성벽 앞)" % pool_paid
	if is_blood_moon_night():
		var bonus := int(balance.get_value("blood_moon", "next_day_bonus_coins", 3))
		_spawn_coin_burst(bonus, float(town_center.get("x", 0.0)) + 50.0, 70.0, "burst")
		extra_txt = " | 붉은 달 보상 +%d엽전(바닥)" % bonus
	if _is_landmark_opened("beacon"):
		_spawn_coin_burst(1, float(town_center.get("x", 0.0)) - 50.0, 30.0, "burst")
		extra_txt += " | 봉화대 세금 +1엽전(바닥)"
	last_dawn_summary = "%d일차 밤 정산: 처치 %d/%d, 획득 +%d엽전, 잔여 %d엽전%s" % [
		day, night_dokkaebi_defeated, night_dokkaebi_spawned, night_coins_earned, king_coins, extra_txt
	]
	dokkaebis.clear()
	_restore_officers_after_night()
	phase_changed.emit(phase, day)
	play_sfx("gong_dawn")


func _enter_day() -> void:
	phase = Phase.DAY
	day += 1
	tonight_wave_plan.clear()
	wave_spawn_index = 0
	wave_spawn_queue = 0
	rest_day_today = is_rest_day(day)
	phase_timer = day_duration + (float(balance.get_value("blood_moon", "rest_day_day_sec_bonus", 20.0)) if rest_day_today else 0.0)
	dusk_triggered_today = false
	# Sprint 34A: 아침 — 농민·목수 귀가 상태 해제(작업 진행률·들고 있던 엽전·농지 위치는 보존되어 이어서 일한다)
	dusk_homing_today = false
	_reset_dusk_homing_on_day()
	rooster_crowed_tonight = false
	owl_schedule_active = false
	owl_active = false
	owl_elapsed = 0.0
	owl_env = 0.0
	peddler["purchases_today"] = 0
	if not dice_board.is_empty():
		dice_board["rolls_today"] = 0
	_roll_weather_for_day()
	if rest_day_today:
		add_banner("붉은 달이 지나간 휴식일 — 낮이 조금 더 깁니다.", 3.0)
	if is_winter() and not is_winter(day - 1):
		add_banner("겨울이 시작되었습니다 — 봄까지 엽전을 비축하세요!", 4.0)
	if is_blood_moon_eve(day):
		# Sprint 14: 붉은 달 전날 징조 — 하늘빛·까마귀 떼·경고 배지·음악 변화
		blood_moon_eve_announced = true
	_apply_daily_upkeep()
	if is_blood_moon_eve(day):
		add_banner("내일 밤 붉은 달이 뜹니다 — 까마귀 떼가 하늘을 덮습니다. 방어를 준비하세요!", 4.5)
		play_sfx("crow")
	# Sprint 17: 큰 귀문 활성화 당일 / 작은 귀문 미션 기한 안내 (유저 모드 문구)
	if day == get_big_gate_activation_day():
		add_banner("오늘 밤부터 큰 귀문이 활성화됩니다 — 오늘이 작은 귀문을 부술 마지막 날입니다. %s" % get_gate_mission_text(), 4.5)
	campfire_wildlife_timer = 0.5
	camp_respawn_timer = float(balance.get_value("vagrant_respawn", "first_delay_sec", 1.5))
	squad_target_small_side = 0
	squad_order_active = false
	if not is_headless_test:
		_ensure_small_gate_guards()
	phase_changed.emit(phase, day)
	_autosave("day_start_d%d" % day)


func _serialize_state() -> Dictionary:
	var hp_save: Array = []
	for hp in hidden_pieces:
		hp_save.append({"id": str(hp.get("id", "")), "discovered": bool(hp.get("discovered", false))})
	return {
		"version": 12,
		"night_reward_pool": night_reward_pool,
		"island_jade_site": island_jade_site,
		"island_events": island_events,
		"story_fragments": story_fragments,
		"explore_buff_timer": explore_buff_timer,
		"explore_buff_kind": explore_buff_kind,
		"intro_completed": intro_completed,
		"general_joined": general_joined,
		"general_present": general_present,
		"general_join_event_active": general_join_event_active,
		"general_join_enemies": general_join_enemies,
		"bull_unlocked": bull_unlocked,
		"bull_discovered": bull_discovered,
		"noru_unlocked": noru_unlocked,
		"noru_discovered": noru_discovered,
		"tiger_unlocked": tiger_unlocked,
		"tiger_discovered": tiger_discovered,
		"hidden_pieces": hp_save,
		"seal_track_timer": seal_track_timer,
		"small_gates": small_gates,
		"exploration_events": exploration_events,
		"cleared_lots": cleared_lots,
		"merchant": merchant,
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
		"royal_seal_dropped": royal_seal_dropped,
		"royal_seal_x": royal_seal_x,
		"hangang_route_passed": hangang_route_passed,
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
		"haetae_discovered": haetae_discovered,
		"cheongryong_discovered": cheongryong_discovered,
		"mount_sites": _mount_sites_runtime,
		"mount_stamina_bonus": mount_stamina_bonus,
		"mount_stamina": mount_stamina,
		"shipyard": shipyard,
		"landmarks": landmarks,
		"signpost_cooldown": signpost_cooldown,
		"cleared_regions": cleared_regions,
		"is_victory": is_victory,
		"post_victory_explore": post_victory_explore,
		"weather_today": weather_today,
		"rain_timer": rain_timer,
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
		"has_sapsal": has_sapsal,
		"companion_discovered": companion_discovered,
		"companion_site": companion_site,
		"outposts": outposts,
		"tools_stolen": tools_stolen,
		"bribes_used": bribes_used,
		"dokkaebis_bribed": dokkaebis_bribed,
		"forests": forests,
		"trees_state": _serialize_trees_state(),
		"peddler_departed": peddler_departed,
		"has_quarry_tech": has_quarry_tech,
		"quarry": quarry,
		"hermit": hermit,
		"hermit_unlocked": hermit_unlocked,
		"stone_statues": stone_statues,
		"statue_guard": statue_guard,
		"statue_harvest": statue_harvest,
		"jade_chests": jade_chests,
		"jade_stolen_total": jade_stolen_total,
	}


func _serialize_trees_state() -> Array:
	var out: Array = []
	for t in trees:
		out.append({"id": str(t.get("id", "")), "alive": bool(t.get("alive", true)), "cleared": bool(t.get("cleared", false)), "cut_orders": int(t.get("cut_orders", 0)), "cut_work": float(t.get("cut_work", 0.0)), "order_coins": int(t.get("order_coins", 0))})
	return out


func _sync_group_trees(group_id: String, trees_left: int, gone: bool) -> void:
	var idx_in_group := 0
	for t in trees:
		if str(t.get("group", "")) == group_id:
			t["alive"] = (not gone) and idx_in_group < trees_left
			if not bool(t["alive"]):
				t["cut_orders"] = 0
				t["cut_work"] = 0.0
			idx_in_group += 1
	_tree_slow_idx_dirty = true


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
	# Sprint 34A: 밤·해질녘 세이브를 이어할 때도 귀가 모드 유지
	dusk_homing_today = phase != Phase.DAY
	king_x = float(d.get("king_x", 0.0))
	king_facing = float(d.get("king_facing", 1.0))
	king_coins = int(d.get("king_coins", 10))
	king_jades = int(d.get("king_jades", 0))
	pouch_ui_last_coins = king_coins
	pouch_ui_timer = 0.0
	pouch_ui_alpha = 0.0
	pouch_coin_fx.clear()
	intro_active = false
	intro_completed = bool(d.get("intro_completed", true))
	_hide_intro_ui()
	if d.get("story_fragments", []) is Array:
		story_fragments.clear()
		for sf_l in (d.get("story_fragments", []) as Array):
			story_fragments.append(str(sf_l))
	explore_buff_timer = float(d.get("explore_buff_timer", 0.0))
	explore_buff_kind = str(d.get("explore_buff_kind", ""))
	if d.get("island_jade_site", {}) is Dictionary:
		var ijs_l: Dictionary = d.get("island_jade_site", {})
		if not island_jade_site.is_empty() and str(ijs_l.get("id", "")) == str(island_jade_site.get("id", "")):
			island_jade_site["coins"] = int(ijs_l.get("coins", 0))
			island_jade_site["opened"] = bool(ijs_l.get("opened", false))
	if d.get("island_events", []) is Array:
		for iel in (d.get("island_events", []) as Array):
			if not (iel is Dictionary):
				continue
			var ied: Dictionary = iel
			for iev_r in island_events:
				if str(iev_r.get("id", "")) == str(ied.get("id", "")):
					iev_r["coins"] = int(ied.get("coins", 0))
					iev_r["completed"] = bool(ied.get("completed", false))
	pouch_tier = int(d.get("pouch_tier", 0))
	pouch_capacity = int(d.get("pouch_capacity", 20))
	king_max_coins = pouch_capacity
	vault_coins = int(d.get("vault_coins", 0))
	vault_jades = int(d.get("vault_jades", 0))
	has_royal_seal = bool(d.get("has_royal_seal", true))
	royal_seal_dropped = bool(d.get("royal_seal_dropped", false))
	royal_seal_x = float(d.get("royal_seal_x", 0.0))
	royal_seal_age = 0.0
	hangang_route_passed = bool(d.get("hangang_route_passed", false))
	if not has_royal_seal and not royal_seal_dropped:
		has_royal_seal = true
	seal_alert_timer = 0.0
	seal_slowmo_timer = 0.0
	village_collapse_timer = 0.0
	village_collapse_triggered = false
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
	# Sprint 21: 성벽은 id로 매칭 — 외성 슬롯이 늘어나도 구버전(2개) 세이브 호환
	if d.get("walls", []) is Array:
		for wl_s in (d.get("walls", []) as Array):
			if not (wl_s is Dictionary):
				continue
			var w: Dictionary = wl_s
			var wid_l := str(w.get("id", ""))
			for i in range(walls.size()):
				if str(walls[i].get("id", "")) != wid_l:
					continue
				walls[i]["tier"] = int(w.get("tier", 0))
				walls[i]["hp"] = float(w.get("hp", 0.0))
				walls[i]["max_hp"] = float(w.get("max_hp", 0.0))
				walls[i]["coins"] = int(w.get("coins", 0))
				walls[i]["collapsed"] = bool(w.get("collapsed", false))
				walls[i]["emergency_work"] = float(w.get("emergency_work", 0.0))
				walls[i]["constructing"] = bool(w.get("constructing", false))
				walls[i]["build_work"] = float(w.get("build_work", 0.0))
				walls[i]["build_sec"] = float(w.get("build_sec", 0.0))
				walls[i]["build_key"] = str(w.get("build_key", ""))
				walls[i]["build_target"] = int(w.get("build_target", 0))
				if bool(walls[i]["collapsed"]):
					emergency_wall_idx = i
				break
	# Sprint 14: towers — 4개(들판 망루 포함)로 늘어남. 구버전(2개)은 id로 매칭해 호환
	if d.get("towers", []) is Array:
		var t_arr: Array = d["towers"]
		for ti2 in range(t_arr.size()):
			var st: Dictionary = t_arr[ti2]
			if not (st is Dictionary):
				continue
			var target_ti := -1
			if st.has("id"):
				for tj in range(towers.size()):
					if str(towers[tj]["id"]) == str(st.get("id", "")):
						target_ti = tj
						break
			elif ti2 < towers.size():
				target_ti = ti2
			if target_ti != -1:
				towers[target_ti]["tier"] = int(st.get("tier", 0))
				towers[target_ti]["coins"] = int(st.get("coins", 0))
				towers[target_ti]["attack_timer"] = float(st.get("attack_timer", 0.0))
				towers[target_ti]["disrupted_timer"] = float(st.get("disrupted_timer", 0.0))
				towers[target_ti]["constructing"] = bool(st.get("constructing", false))
				towers[target_ti]["build_work"] = float(st.get("build_work", 0.0))
				towers[target_ti]["build_sec"] = float(st.get("build_sec", 0.0))
				towers[target_ti]["build_key"] = str(st.get("build_key", ""))
				towers[target_ti]["build_target"] = int(st.get("build_target", 0))
	if d.get("shops", []) is Array and (d["shops"] as Array).size() == shops.size():
		for i in range(shops.size()):
			var s: Dictionary = d["shops"][i]
			shops[i]["stock"] = int(s.get("stock", 0))
	if d.get("farm_plots", []) is Array and (d["farm_plots"] as Array).size() >= farm_plots.size():
		for i in range((d["farm_plots"] as Array).size()):
			var fp: Dictionary = d["farm_plots"][i]
			var fp_d := {"x": float(fp.get("x", 0.0)), "side": int(fp.get("side", -1 if float(fp.get("x", 0.0)) < 0.0 else 1)), "built": bool(fp.get("built", false)), "coins": int(fp.get("coins", 0)), "constructing": bool(fp.get("constructing", false)), "build_work": float(fp.get("build_work", 0.0)), "build_sec": float(fp.get("build_sec", 0.0)), "build_key": str(fp.get("build_key", "")), "build_target": int(fp.get("build_target", 0))}
			if i < farm_plots.size():
				farm_plots[i]["built"] = bool(fp_d["built"])
				farm_plots[i]["coins"] = int(fp_d["coins"])
				farm_plots[i]["constructing"] = bool(fp_d["constructing"])
				farm_plots[i]["build_work"] = float(fp_d["build_work"])
				farm_plots[i]["build_sec"] = float(fp_d["build_sec"])
				farm_plots[i]["build_key"] = str(fp_d["build_key"])
				farm_plots[i]["build_target"] = int(fp_d["build_target"])
			else:
				farm_plots.append(fp_d)
	if d.get("hidden_tree", {}) is Dictionary:
		var ht: Dictionary = d["hidden_tree"]
		hidden_tree["coins"] = int(ht.get("coins", 0))
		hidden_tree["opened"] = bool(ht.get("opened", false))
	_merge_saved_dict(hidden_shrine, d.get("hidden_shrine", {}))
	if d.get("hidden_pieces", []) is Array:
		for shp in (d.get("hidden_pieces", []) as Array):
			if shp is Dictionary:
				var hp_r := get_hidden_piece_by_id(str(shp.get("id", "")))
				if not hp_r.is_empty():
					hp_r["discovered"] = bool(shp.get("discovered", false))
					_jangseung_cache_dirty = true
	night_reward_pool = int(d.get("night_reward_pool", 0))
	_merge_saved_dict(peddler, d.get("peddler", {}))
	_merge_saved_dict(dice_board, d.get("dice_board", {}))
	_merge_saved_dict(town_center, d.get("town_center", {}))
	if d.get("fire_carts", []) is Array and (d["fire_carts"] as Array).size() == fire_carts.size():
		for i in range(fire_carts.size()):
			var fc: Dictionary = d["fire_carts"][i]
			fire_carts[i]["tier"] = int(fc.get("tier", 0))
			fire_carts[i]["coins"] = int(fc.get("coins", 0))
			fire_carts[i]["attack_timer"] = float(fc.get("attack_timer", 0.0))
			fire_carts[i]["constructing"] = bool(fc.get("constructing", false))
			fire_carts[i]["build_work"] = float(fc.get("build_work", 0.0))
			fire_carts[i]["build_sec"] = float(fc.get("build_sec", 0.0))
			fire_carts[i]["build_key"] = str(fc.get("build_key", ""))
			fire_carts[i]["build_target"] = int(fc.get("build_target", 0))
	# portals
	var reg: Dictionary = _get_region()
	var p_hp := float(reg.get("portal_hp", balance.get_value("portals", "hp", 60.0)))
	if d.get("portals", []) is Array and (d["portals"] as Array).size() == 2:
		for i in range(2):
			var p: Dictionary = d["portals"][i]
			portals[i]["hp"] = float(p.get("hp", p_hp))
			portals[i]["max_hp"] = float(p.get("max_hp", p_hp))
			portals[i]["destroyed"] = bool(p.get("destroyed", false))
	# Sprint 17: 작은 귀문 · 확장 맵 탐험 이벤트 복원 (구버전 세이브에는 없으므로 기본값)
	if d.get("small_gates", []) is Array:
		for sgl in (d.get("small_gates", []) as Array):
			if sgl is Dictionary:
				for gi_l in range(small_gates.size()):
					if str(small_gates[gi_l].get("id", "")) == str(sgl.get("id", "")):
						small_gates[gi_l]["hp"] = float(sgl.get("hp", small_gates[gi_l].get("hp", 0.0)))
						small_gates[gi_l]["max_hp"] = float(sgl.get("max_hp", small_gates[gi_l].get("max_hp", 0.0)))
						small_gates[gi_l]["destroyed"] = bool(sgl.get("destroyed", false))
						small_gates[gi_l]["encounter_done"] = bool(sgl.get("encounter_done", small_gates[gi_l].get("encounter_done", false)))
	if d.get("exploration_events", []) is Array:
		for evl in (d.get("exploration_events", []) as Array):
			if evl is Dictionary:
				var cur_ev := get_exploration_event_by_id(str(evl.get("id", "")))
				if not cur_ev.is_empty():
					cur_ev["coins"] = int(evl.get("coins", 0))
					cur_ev["completed"] = bool(evl.get("completed", false))
					cur_ev["triggered"] = bool(evl.get("triggered", false))
					cur_ev["ambush_alive"] = int(evl.get("ambush_alive", 0))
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
				"carry_coins": int(u.get("carry_coins", 0)),
				"deliver_timer": float(u.get("deliver_timer", 0.0)),
				"hp": float(u.get("hp", 0.0)),
				"max_hp": float(u.get("max_hp", 0.0)),
				"downed": bool(u.get("downed", false)),
				"regen_delay": float(u.get("regen_delay", 0.0)),
				"revive_coins": int(u.get("revive_coins", 0)),
				"facing": float(u.get("facing", 1.0)),
				"thrust_timer": float(u.get("thrust_timer", 0.0)),
				"officer_mode": str(u.get("officer_mode", "")),
				"archer_slot_side": int(u.get("archer_slot_side", SLOT_UNASSIGNED)),
				"archer_slot_index": int(u.get("archer_slot_index", 0)),
				"archer_slot_x": float(u.get("archer_slot_x", 0.0)),
				"archer_slot_depth": get_archer_slot_depth(int(u.get("archer_slot_index", 0))),
				"officer_slot_side": int(u.get("officer_slot_side", SLOT_UNASSIGNED)),
				"officer_slot_index": int(u.get("officer_slot_index", 0)),
				"officer_commit_side": int(u.get("officer_commit_side", 0)),
			})
	# mount
	current_mount = str(d.get("current_mount", "horse"))
	if not balance.data.get("mounts", {}).has(current_mount):
		current_mount = "horse"
	haetae_unlocked = bool(d.get("haetae_unlocked", false))
	cheongryong_unlocked = bool(d.get("cheongryong_unlocked", false))
	# 구버전 세이브(§unlocked만 있거나 신규 필드 없음) 호환: .get(key, default)
	haetae_discovered = bool(d.get("haetae_discovered", haetae_unlocked))
	cheongryong_discovered = bool(d.get("cheongryong_discovered", cheongryong_unlocked))
	bull_unlocked = bool(d.get("bull_unlocked", false))
	bull_discovered = bool(d.get("bull_discovered", bull_unlocked))
	noru_unlocked = bool(d.get("noru_unlocked", false))
	noru_discovered = bool(d.get("noru_discovered", noru_unlocked))
	tiger_unlocked = bool(d.get("tiger_unlocked", false))
	tiger_discovered = bool(d.get("tiger_discovered", tiger_unlocked))
	seal_track_timer = float(d.get("seal_track_timer", 0.0))
	mount_stamina_bonus = int(d.get("mount_stamina_bonus", 0))
	if d.get("mount_sites", []) is Array:
		for sm in (d.get("mount_sites", []) as Array):
			if sm is Dictionary:
				var smid := str(sm.get("id", ""))
				var rts := _get_mount_site_runtime(smid)
				if not rts.is_empty():
					rts["coins"] = 0
					# Sprint 19: 옥 봉헌 슬롯 진행도 복원 · 봉헌은 끝났는데 강림 이벤트 전에 저장된 경우 이어서 강림
					rts["paid_jades"] = clampi(int(sm.get("paid_jades", 0)), 0, int(rts.get("cost", 0)))
					if _is_mount_unlocked(smid):
						rts["paid_jades"] = int(rts.get("cost", 0))
						rts["appearing"] = false
						rts["appear_t"] = 0.0
						rts["fx_stage"] = 0
					elif int(rts["paid_jades"]) >= int(rts.get("cost", 0)):
						rts["appearing"] = true
						rts["appear_t"] = 0.0
						rts["fx_stage"] = 0
	_apply_mount_stats(current_mount)
	mount_stamina = clampf(float(d.get("mount_stamina", mount_max_stamina)), 0.0, mount_max_stamina)
	# Sprint 13: 조선소/랜드마크/월드맵/날씨/탐험 진행 복원 (신규 필드는 모두 기본값 폴백)
	_merge_saved_dict(shipyard, d.get("shipyard", {}))
	if d.get("landmarks", []) is Array:
		for slm in (d.get("landmarks", []) as Array):
			if slm is Dictionary:
				var cur_lm := _get_landmark(str(slm.get("id", "")))
				if not cur_lm.is_empty():
					cur_lm["coins"] = int(slm.get("coins", 0))
					cur_lm["opened"] = bool(slm.get("opened", false))
	signpost_cooldown = float(d.get("signpost_cooldown", 0.0))
	# Sprint 14: 삽살개 동반자 · 외곽 전초기지 복원 (구버전은 기본값)
	has_sapsal = bool(d.get("has_sapsal", false))
	companion_discovered = bool(d.get("companion_discovered", has_sapsal))
	if not companion_site.is_empty() and d.get("companion_site", {}) is Dictionary:
		_merge_saved_dict(companion_site, d.get("companion_site", {}))
	if d.get("outposts", []) is Array:
		for sop in (d.get("outposts", []) as Array):
			if sop is Dictionary:
				for op in outposts:
					if str(op.get("id", "")) == str(sop.get("id", "")):
						op["coins"] = int(sop.get("coins", 0))
						op["built"] = bool(sop.get("built", false))
						op["site_ready"] = bool(sop.get("site_ready", false))
						op["build_work"] = float(sop.get("build_work", 0.0))
						op["constructing"] = bool(sop.get("constructing", false)) or bool(sop.get("site_ready", false))
						op["build_sec"] = float(sop.get("build_sec", 0.0))
						op["build_key"] = str(sop.get("build_key", "outpost"))
						op["build_target"] = int(sop.get("build_target", 0))
	peddler_departed = bool(d.get("peddler_departed", false))
	if not peddler.is_empty():
		peddler["departed"] = peddler_departed
	if d.get("forests", []) is Array:
		for sf in (d.get("forests", []) as Array):
			if sf is Dictionary:
				for f in forests:
					if str(f.get("id", "")) == str(sf.get("id", "")):
						f["trees_left"] = int(sf.get("trees_left", f.get("trees", 6)))
						f["cut_orders"] = int(sf.get("cut_orders", 0))
						f["cut_work"] = float(sf.get("cut_work", 0.0))
						f["warned"] = bool(sf.get("warned", false))
						f["gone"] = bool(sf.get("gone", false))
						_sync_group_trees(str(f.get("id", "")), int(f["trees_left"]), bool(f["gone"]))
	# Sprint 16 (seq 88): 나무별 상태(살아 있음/벌목) 복원 — 구버전 세이브에는 없으므로 위 숲 동기화 기본값 사용
	if d.get("trees_state", []) is Array:
		for st_t in (d.get("trees_state", []) as Array):
			if not (st_t is Dictionary):
				continue
			var tid_s := str(st_t.get("id", ""))
			for t in trees:
				if str(t.get("id", "")) == tid_s:
					_tree_slow_idx_dirty = true
					t["alive"] = bool(st_t.get("alive", true))
					t["cleared"] = bool(st_t.get("cleared", not bool(st_t.get("alive", true))))
					t["cut_orders"] = int(st_t.get("cut_orders", 0))
					t["cut_work"] = float(st_t.get("cut_work", 0.0))
					t["order_coins"] = int(st_t.get("order_coins", 0))
					break
	# Sprint 18: 벌목 터 복원 (구버전 v7 세이브는 벌목된 나무에서 터를 재구성)
	cleared_lots.clear()
	if d.get("cleared_lots", []) is Array:
		for lot_s in (d.get("cleared_lots", []) as Array):
			if lot_s is Dictionary:
				var lot_d: Dictionary = lot_s
				cleared_lots.append({"x": float(lot_d.get("x", 0.0)), "tree_id": str(lot_d.get("tree_id", "")), "built": bool(lot_d.get("built", false)), "constructing": bool(lot_d.get("constructing", false)), "coins": int(lot_d.get("coins", 0)), "build_work": float(lot_d.get("build_work", 0.0)), "build_sec": float(lot_d.get("build_sec", 0.0)), "build_key": str(lot_d.get("build_key", "")), "build_target": int(lot_d.get("build_target", 0)), "assigned_builders": 0, "thick": bool(lot_d.get("thick", false)), "wildlife": bool(lot_d.get("wildlife", false))})
	_rebuild_cleared_lots_from_trees()
	# Sprint 18: 보부상 상태 복원 (구버전은 기본값)
	if d.get("merchant", {}) is Dictionary and not (d.get("merchant", {}) as Dictionary).is_empty():
		_merge_saved_dict(merchant, d.get("merchant", {}))
	merchant["assigned_builders"] = 0
	# Sprint 18: 새 상태 초기화
	speed_tier = 0
	speed_tier_override = -1
	stamina_tired = false
	king_invuln = 0.0
	slot_fly_fx.clear()
	slot_burst_fx.clear()
	has_quarry_tech = bool(d.get("has_quarry_tech", false))
	if not quarry.is_empty() and d.get("quarry", {}) is Dictionary:
		_merge_saved_dict(quarry, d.get("quarry", {}))
	hermit_unlocked = bool(d.get("hermit_unlocked", false))
	if not hermit.is_empty() and d.get("hermit", {}) is Dictionary:
		_merge_saved_dict(hermit, d.get("hermit", {}))
	if d.get("jade_chests", []) is Array:
		for sjc in (d.get("jade_chests", []) as Array):
			if sjc is Dictionary:
				for jc in jade_chests:
					if str(jc.get("id", "")) == str(sjc.get("id", "")):
						jc["coins"] = int(sjc.get("coins", 0))
						jc["opened"] = bool(sjc.get("opened", false))
	if d.get("stone_statues", []) is Array:
		for sst in (d.get("stone_statues", []) as Array):
			if sst is Dictionary:
				for stq in stone_statues:
					if str(stq.get("id", "")) == str(sst.get("id", "")):
						stq["opened"] = bool(sst.get("opened", false))
	statue_guard = bool(d.get("statue_guard", false))
	statue_harvest = bool(d.get("statue_harvest", false))
	jade_stolen_total = int(d.get("jade_stolen_total", 0))
	tools_stolen = int(d.get("tools_stolen", 0))
	bribes_used = int(d.get("bribes_used", 0))
	dokkaebis_bribed = int(d.get("dokkaebis_bribed", 0))
	cleared_regions.clear()
	if d.get("cleared_regions", []) is Array:
		for cr in (d.get("cleared_regions", []) as Array):
			var cri := int(cr)
			if not cleared_regions.has(cri):
				cleared_regions.append(cri)
	is_victory = bool(d.get("is_victory", false))
	if is_victory and not cleared_regions.has(region_idx):
		cleared_regions.append(region_idx)
	post_victory_explore = bool(d.get("post_victory_explore", false))
	weather_today = str(d.get("weather_today", "clear"))
	weather_forced = ""
	rain_timer = float(d.get("rain_timer", 0.0))
	rain_intensity = 1.0 if (weather_today == "rain" and rain_timer > 0.0) else 0.0
	water_ripples.clear()
	general["x"] = float(d.get("general_x", general.get("x", 0.0)))
	general["state"] = GeneralState.FOLLOW_KING
	general["bubble"] = ""
	general["target_wall_idx"] = -1
	if d.has("general_joined"):
		general_joined = bool(d.get("general_joined", general_joined))
	if d.has("general_present"):
		general_present = bool(d.get("general_present", general_joined))
	general_join_event_active = bool(d.get("general_join_event_active", false))
	general_join_enemies = int(d.get("general_join_enemies", 0))
	if general_joined:
		_ensure_archer_shop()
	else:
		general_present = false
	general["joined"] = general_joined
	general["present"] = general_present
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
		if tonight_wave_plan.is_empty():
			tonight_wave_plan = _build_tonight_wave_plan(day)
		wave_spawn_queue = get_night_wave_count(day)
		wave_spawn_index = mini(tonight_wave_plan.size(), maxi(0, int(d.get("wave_spawn_index", 0))))
		wave_spawn_timer = 0.6
		_build_brute_spawn_queue()
		_advance_brute_spawns(maxf(0.0, night_duration - phase_timer))
	elif phase == Phase.DAWN_SUMMARY:
		phase_timer = maxf(phase_timer, dawn_summary_sec)
	game_started = true
	if not is_headless_test:
		_ensure_small_gate_guards()
	_hide_overlays()
	if is_victory and not post_victory_explore:
		_show_result_overlay(true)
	return true


func _spawn_unit(job: Job, x_pos: float) -> void:
	units.append({
		"job": job,
		"x": x_pos,
		"home_x": x_pos,
		"work_timer": 3.0,
		"attack_timer": 0.0,
		"carry_coins": 0,
		"deliver_timer": 0.0,
		"hp": 0.0,
		"max_hp": 0.0,
		"downed": false,
		"regen_delay": 0.0,
		"revive_coins": 0,
		"facing": 1.0,
		"thrust_timer": 0.0,
		"officer_mode": "",
		"archer_slot_side": SLOT_UNASSIGNED,
		"archer_slot_index": 0,
		"archer_slot_x": 0.0,
		"archer_slot_depth": 0.0,
		"officer_slot_side": SLOT_UNASSIGNED,
		"officer_slot_index": 0,
		"officer_commit_side": 0,
		"gate_slot": -1,
	})


func _spawn_dokkaebi(side: int, variant_id: String = "", from_gate: String = "") -> void:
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
	# Sprint 17: 2단계 귀문 — 초반은 작은 귀문, 큰 귀문 활성화 후에는 남은 작은 귀문과 큰 귀문에서 동시 스폰
	# (초반 압박 완화: 큰 귀문 비활성 구간에는 특수 개체[어보도둑·거대·날도깨비]만 먼 큰 귀문에서 나온다)
	var gate := from_gate
	if gate == "":
		var early_special: Array = balance.get_value("small_gates", "early_special_from_big_gate", ["thief", "brute", "flyer"])
		if not is_big_gate_active() and early_special.has(vid):
			gate = "big"
		else:
			gate = pick_spawn_gate(side)
	var spawn_x := left_portal_x if side < 0 else right_portal_x
	if gate == "small":
		var sg := get_small_gate(side)
		if not sg.is_empty() and not bool(sg.get("destroyed", false)):
			spawn_x = float(sg["x"])
		else:
			gate = "big"
	var e := {
		"side": side,
		"x": spawn_x,
		"from_gate": gate,
		"gate_guard_side": 0,
		"gate_home_x": 0.0,
		"role": "",
		"ambush_id": "",
		"hp": hp,
		"max_hp": hp,
		"attack_timer": 0.0,
		"variant": vid,
		"label": str(vcfg.get("label", "도깨비")),
		"speed_mult": float(vcfg.get("speed_mult", 1.0)),
		"damage_mult": float(vcfg.get("damage_mult", 1.0)),
		"cd_mult": float(vcfg.get("cd_mult", 1.0)),
		"wall_damage_mult": float(vcfg.get("wall_damage_mult", 1.0)),
		"flying": bool(vcfg.get("flying", false)),
		"leap_walls": bool(vcfg.get("leap_walls", false)),
		"target": str(vcfg.get("target", "king")),
		"steal_tool": bool(vcfg.get("steal_tool", false)),
		"steal_seal": bool(vcfg.get("steal_seal", false)),
		"steal_windup_sec": float(vcfg.get("steal_windup_sec", 0.9)),
		"rock_timer": float(vcfg.get("rock_interval_sec", 5.0)),
		"summon_timer": float(vcfg.get("summon_interval_sec", 10.0)),
		"stagger_timer": 0.0,
		"bribed": false,
		"bribe_state": "",
		"bribe_x": 0.0,
		"retreat_timer": 0.0,
		"thief_windup": 0.0,
		"fleeing": false,
		"from_peddler": false,
		"dash_state": "",
		"dash_timer": 0.0,
		"dash_dir": 1.0,
		"dash_target": "",
		"dash_unit_idx": -1,
		"dash_cd_timer": 0.0,
		"stolen_coins": 0,
		"bribe_cid": -1,
		"bribe_satisfy": true,
		"carried_tool": "",
		"carrying_seal": false,
		"seal_escape_gate_x": 0.0,
		"seal_escape_speed": 0.0,
		"seal_bait_pause": 0.0,
	}
	dokkaebis.append(e)
	if vid == "brute" and not brute_warned_tonight:
		brute_warned_tonight = true
		add_banner("거대 도깨비 출현! 바위 투척·잡귀 소환 — 화차/불로 잡으세요!", 3.0)
	elif vid == "flyer" and not flyer_warned_tonight:
		flyer_warned_tonight = true
		add_banner("날도깨비 출현! 성벽을 넘어 백성을 노립니다 — 지붕 망루(Lv.2)로 격추하세요!", 3.2)
	elif vid == "thief":
		thief_spawned_tonight += 1
		if not thief_warned_tonight:
			thief_warned_tonight = true
			add_banner("어보도둑 출현! 금빛 도적이 성벽을 뛰어넘어 세자를 노립니다 — 막거나 피하세요!", 3.5)
			play_sfx("thief")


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
	var eve_badge := ""
	if day > 1 and is_blood_moon_eve(day):
		eve_badge = "  |  ☾ 붉은 달 징조"
	if is_king_exposed_at_night():
		eve_badge += "  |  ⚠ 성벽 밖 노출"
	var terr_badge := "  |  영토 안" if is_in_territory(king_x) else "  |  영토 밖"
	if not debug_mode:
		# Sprint 29 (29): 플레이 모드 HUD — 필요한 핵심만 1줄 (섬 이름·일차·시간대·엽전/실제 한도·옥 + 경고 배지)
		return "%s · %d일차 · %s  |  엽전 %d/%d · 옥 %d%s" % [
			str(_get_region().get("island_name", region_name)), day, p_str, king_coins, get_coin_capacity(), king_jades, eve_badge
		]
	return "%s · %d일차 · %s · %s (%.0f초)  |  엽전(체력): %d/%d · 옥: %d  |  어보: %s  |  부적: %s  |  위협 x%.2f%s" % [
		region_name, day, get_season_name(), p_str, maxf(0.0, phase_timer), king_coins, king_max_coins, king_jades, seal_str, tal_str, get_wave_scale_multiplier(), eve_badge
	]


func get_mount_roster_text() -> String:
	var parts: Array = []
	for mid in ["horse", "bull", "noru", "tiger", "haetae"]:
		if mid == "horse":
			parts.append("조랑말 탑승")
		else:
			parts.append("%s %s" % [_mount_label(mid), _mount_user_status(mid)])
	return " · ".join(PackedStringArray(parts))


func get_user_exploration_text() -> String:
	# 유저 모드용 탐험 요약 (px·좌표·테스트 문구 없음)
	var h_txt := get_mount_roster_text()
	var s_txt := "삽살개 " + ("동반" if has_sapsal else ("발견" if companion_discovered else "미발견"))
	var st_parts: Array = []
	for stq in stone_statues:
		if bool(stq.get("opened", false)):
			st_parts.append(str(stq["label"]) + " 봉헌")
	var out := "탐험 · 배 수리 %d/%d · 폐허 %s\n%s · %s" % [
		int(shipyard.get("stage", 0)), (shipyard.get("stages", []) as Array).size(),
		"완료" if _is_landmark_opened("ruins") else "미발견", h_txt, s_txt,
	]
	if not hidden_pieces.is_empty():
		out += "\n" + get_hidden_piece_summary_text()
	if not st_parts.is_empty():
		out += " · " + " · ".join(PackedStringArray(st_parts))
	if hermit_unlocked:
		out += " · 장군 각성"
	if not jade_stage_text().is_empty():
		out += "\n" + jade_stage_text()
	out += "\n" + get_gate_mission_text()
	out += "\n탐험 이벤트 %d/%d 완료 · 모닥불 사냥감 %d/%d 마리" % [get_exploration_events_completed_count(), exploration_events.size(), get_campfire_wildlife_count(), get_campfire_max_alive()]
	return out


func jade_stage_text() -> String:
	var rem := 0
	for jc in jade_chests:
		if not bool(jc.get("opened", false)):
			rem += 1
	if rem == 0:
		return "보석 상자: 모두 개방"
	var unlocked: Array = []
	for ms in _mount_sites_runtime:
		if _is_mount_discovered(str(ms["id"])):
			unlocked.append(str(ms["label"]))
	if unlocked.is_empty():
		return "보석 상자 %d개 남음 — 동쪽 끝 유적에서 옥을 찾아 영수를 강림시키세요" % rem
	return "보석 상자 %d개 남음" % rem


func _get_debug_status_text() -> String:
	var rng := get_unlocked_x_range()
	var plan: Array[Dictionary] = get_tonight_wave_plan()
	var phase_names: Array = ["낮", "해질녘", "밤", "새벽"]
	var phase_name := str(phase_names[clampi(int(phase), 0, 3)])
	var wl := 0.0
	var wr := 0.0
	var wlt := 0
	var wrt := 0
	if walls.size() >= 2:
		wl = float(walls[0]["hp"])
		wr = float(walls[1]["hp"])
		wlt = int(walls[0]["tier"])
		wrt = int(walls[1]["tier"])
	var tower_tiers: Array = []
	for tw in towers:
		tower_tiers.append(str(int(tw["tier"])))
	var fc_tiers: Array = []
	for fc in fire_carts:
		fc_tiers.append(str(int(fc["tier"])))
	var terr_b := get_territory_bounds()
	var outer_txt: Array = []
	for w in walls:
		if bool(w.get("outer", false)):
			outer_txt.append("%s:%s" % [str(w.get("id", "")).replace("wall_", ""), "Lv%d" % int(w["tier"]) if int(w["tier"]) > 0 else "\u2014"])
	var gp_dbg := get_gate_attack_party()
	var ap_dbg := get_archer_defense_plan(gp_dbg.get("archers", []))
	var op_dbg := get_officer_defense_plan()
	var off_dbg: Array = []
	for ent_od in (op_dbg.get("entries", []) as Array):
		var oui := int(ent_od["unit_idx"])
		if oui < 0 or oui >= units.size():
			continue
		var u_dbg: Dictionary = units[oui]
		if int(u_dbg["job"]) != Job.OFFICER:
			continue
		_ensure_officer_stats(u_dbg)
		var oside := int(ent_od.get("side", 0))
		var stag := "서" if oside < 0 else ("동" if oside > 0 else "중")
		off_dbg.append("%s:%s HP%d/%d%s" % [stag, str(u_dbg.get("officer_mode", "")), int(ceil(float(u_dbg.get("hp", 0.0)))), int(float(u_dbg.get("max_hp", 0.0))), ("↓엽전%d" % maxi(0, get_officer_revive_cost() - int(u_dbg.get("revive_coins", 0)))) if bool(u_dbg.get("downed", false)) else ""])
	var ap_txt := "서 %d · 동 %d" % [int(ap_dbg["west"]), int(ap_dbg["east"])]
	if int(ap_dbg["center"]) > 0:
		ap_txt += " · 중앙 %d" % int(ap_dbg["center"])
	if bool(gp_dbg.get("active", false)):
		ap_txt += " (공략 파견 %d)" % int(gp_dbg.get("support_count", 0))
	var op_txt := "서 %d · 동 %d" % [int(op_dbg["west"]), int(op_dbg["east"])]
	if int(op_dbg["center"]) > 0:
		op_txt += " · 중앙 %d" % int(op_dbg["center"])
	return "[개발자 모드] F1/` 토글 · ?dev=1\n왕 x=%.0f (%s) · 열린 범위 [%.0f, %.0f]\n%d일차 · %s (%.0f초) · 위협 x%.2f · 영토 [%.0f, %.0f]\n웨이브 예정 %d · 스폰 %d · 처치 %d · 필드 %d\n성벽 L %.0f/%.0f Lv%d · R %.0f/%.0f Lv%d · 외성 [%s]\n활잡이 %s · 무관 %s [%s]\n자원 엽전 %d/%d · 옥 %d(금고 %d) · 석재기술 %s\n본진 %d단계 · 망루 [%s] · 화차 [%s] · 전초 %d/%d\n날씨 %s · 기력 %.0f/%.0f · 보석상자 %d/%d\n디버그키 N 밤/낮 · R 비 · C 엽전 · Z 옥+5 · X 작은 귀문 봉쇄 · V 본진 단계+1 · Y 영토 데모 · E 성벽 · B 전투 · K 어보낙하 · L 어보탈취 · Q/H/J/2/3 먼 구역 · - 궁수배치 · = 무관벽 · , 무관몸빵 · . 귀문공략 · ; 궁수고정 · ' 무관분산 · F10 무관쓰러짐 · /·\\ 시점" % [
		king_x, get_sector_name_at(king_x), rng.x, rng.y,
		day, phase_name, maxf(0.0, phase_timer), get_wave_scale_multiplier(), terr_b.x, terr_b.y,
		plan.size(), night_dokkaebi_spawned, night_dokkaebi_defeated, dokkaebis.size(),
		wl, float(walls[0]["max_hp"]) if walls.size() >= 2 else 0.0, wlt, wr, float(walls[1]["max_hp"]) if walls.size() >= 2 else 0.0, wrt, ",".join(PackedStringArray(outer_txt)),
		ap_txt, op_txt, ", ".join(PackedStringArray(off_dbg)),
		king_coins, get_coin_capacity(), king_jades, vault_jades, "해금" if has_quarry_tech else "미해금",
		get_town_tier(), ",".join(PackedStringArray(tower_tiers)), ",".join(PackedStringArray(fc_tiers)),
		_ready_outposts_count(), outposts.size(),
		weather_today, mount_stamina, mount_max_stamina, _opened_chests_count(), jade_chests.size(),
	]


func _ready_outposts_count() -> int:
	var c := 0
	for op in outposts:
		if bool(op.get("built", false)):
			c += 1
	return c


func _opened_chests_count() -> int:
	var c := 0
	for jc in jade_chests:
		if bool(jc.get("opened", false)):
			c += 1
	return c


func _update_hud() -> void:
	if hud_label == null:
		return
	if intro_active:
		return
	hud_label.text = get_hud_summary_text()
	# Sprint 29 (29): 플레이 모드(개발자 모드 아님)는 상시 나열 텍스트를 숨기고 필요한 순간에만 보여준다
	var play_mode_hud := not debug_mode
	if hud_top_bg != null:
		var flash_job := job_loss_flash_timer > 0.0
		hud_top_bg.size = Vector2(830, 120) if debug_mode else Vector2(640, 78 if (flash_job and debug_label != null) else 46)
	if job_hud_label != null:
		job_hud_label.text = get_job_hud_text()
		job_hud_label.add_theme_color_override("font_color", Color(1.0, 0.48, 0.40) if job_loss_flash_timer > 0.0 else Color(0.94, 0.92, 0.84))
		job_hud_label.visible = debug_mode or job_loss_flash_timer > 0.0
	if stage_hud_label != null:
		stage_hud_label.text = get_stage_hud_text()
		stage_hud_label.visible = debug_mode
	if seal_alert_label != null:
		var sat := get_seal_alert_text()
		seal_alert_label.visible = sat != ""
		if sat != "":
			seal_alert_label.text = sat
			var pulse := 0.72 + 0.28 * sin(anim_time * 10.0)
			seal_alert_label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.32, pulse) if royal_seal_dropped else Color(1.0, 0.44, 0.36, pulse))
	if coin_count_label != null:
		coin_count_label.text = "x %d" % king_coins
	if jade_label != null:
		jade_label.text = "옥 x %d" % king_jades
	if pouch_text_label != null:
		pouch_text_label.text = "주머니 %d/%d" % [get_pouch_used(), get_pouch_max()]
	if resource_label != null:
		resource_label.text = "석재 기술: %s" % ("해금" if has_quarry_tech else "미해금")
	if res_panel != null:
		res_panel.visible = debug_mode and not intro_active
	if speed_label != null:
		speed_label.visible = debug_mode
	if speed_label != null:
		var tier_name := "정지"
		if king_moving:
			match speed_tier:
				2: tier_name = "전력질주"
				1: tier_name = "달리기"
				_: tier_name = "걷기"
		if stamina_tired:
			tier_name += " · 지침(헥헥)"
		speed_label.text = "이동: %s  ·  기력 %d/%d" % [tier_name, int(mount_stamina), int(mount_max_stamina)]
		speed_label.add_theme_color_override("font_color", Color(1.0, 0.62, 0.42) if stamina_tired else (Color(1.0, 0.86, 0.42) if speed_tier == 2 else Color(0.86, 0.94, 1.0)))
	if stamina_bar != null:
		stamina_bar.max_value = mount_max_stamina
		stamina_bar.value = mount_stamina
		stamina_bar.modulate = Color(1.0, 0.48, 0.36) if stamina_tired else (Color(0.56, 0.94, 0.86) if speed_tier == 2 else Color(0.58, 0.74, 0.94))
	if debug_label != null:
		debug_label.visible = debug_mode
		if debug_mode:
			debug_label.text = _get_debug_status_text()
	if pouch_bar != null:
		pouch_bar.max_value = get_pouch_max()
		pouch_bar.value = get_pouch_used()
		pouch_bar.modulate = Color(1.0, 0.36, 0.32) if is_pouch_full() else Color(0.95, 0.80, 0.32)
	if status_label != null:
		status_label.visible = debug_mode
	if is_game_over:
		status_label.text = "패배: %s" % game_over_reason
	elif is_victory:
		status_label.text = "승리: %s 섬 클리어! 월드맵(M)에서 출항" % str(_get_region().get("name", ""))
	else:
		status_label.text = "방랑자 %d | 백성 %d | 활잡이 %d | 목수 %d | 농민 %d | 무관 %d | 도깨비 %d  |  본진 %d단계 · 군량 %d · 옥 %d" % [
			count_units(Job.VAGRANT),
			count_units(Job.PEASANT),
			count_units(Job.ARCHER),
			count_units(Job.BUILDER),
			count_units(Job.FARMER),
			count_units(Job.OFFICER),
			dokkaebis.size(),
			get_town_tier(),
			get_daily_upkeep(),
			king_jades,
		]
	if explore_label != null:
		explore_label.text = get_exploration_summary_text() if debug_mode else get_user_exploration_text()
		explore_label.visible = debug_mode
	if pool_label != null:
		if debug_mode:
			var ptxt := get_night_reward_pool_text()
			pool_label.visible = ptxt != ""
			pool_label.text = ptxt
		else:
			# 플레이 모드: 밤 보상 풀은 짧은 한 줄로만
			var show_pool_play := night_reward_pool > 0 or phase == Phase.NIGHT
			pool_label.visible = show_pool_play and night_reward_pool > 0
			pool_label.text = "밤 보상 풀 %d닢" % night_reward_pool
	if hidden_hud_label != null:
		var htxt := get_hidden_piece_summary_text()
		var hint_txt := get_hidden_piece_hint_text()
		var warn_txt := jangseung_warn_text if jangseung_warn_timer > 0.0 else ""
		if debug_mode:
			var hlines: Array = [htxt]
			if warn_txt != "":
				hlines.append("⚠ " + warn_txt)
			elif hint_txt != "":
				hlines.append(hint_txt)
			hidden_hud_label.text = "\n".join(PackedStringArray(hlines))
			hidden_hud_label.visible = true
			hidden_hud_label.add_theme_color_override("font_color", Color(1.0, 0.72, 0.46) if warn_txt != "" else Color(0.78, 0.96, 0.84))
		else:
			# 플레이 모드: 히든피스 목록·힌트 나열은 숨기고, 장승 경고만 짧게 띄운다
			hidden_hud_label.visible = warn_txt != ""
			hidden_hud_label.text = "⚠ " + warn_txt if warn_txt != "" else ""
			hidden_hud_label.add_theme_color_override("font_color", Color(1.0, 0.72, 0.46))
	if notify_label != null:
		var nt := get_play_notify_text()
		notify_label.visible = nt != "" and not intro_active and island_entry_timer <= 0.0
		if nt != "":
			notify_label.text = nt
	if btn_dev != null:
		btn_dev.visible = debug_mode
	if drop_gesture_label != null:
		var show_drop := drop_gesture_active or key_drop_held or drop_gesture_linger > 0.0
		drop_gesture_label.visible = show_drop
		if show_drop:
			drop_gesture_label.text = "↓ 엽전 드롭 — 떨어뜨림 %d닢 · 남은 주머니 %d/%d" % [drop_gesture_total, get_pouch_free(), get_pouch_max()]
	if pouch_canvas != null:
		pouch_canvas.alpha_ui = pouch_ui_alpha
		pouch_canvas.slide = pouch_ui_slide
		pouch_canvas.reason = pouch_ui_reason
		var pv := pouch_ui_alpha > 0.001
		pouch_canvas.visible = pv
		if pv:
			pouch_canvas.queue_redraw()
	if jade_panel != null:
		jade_panel.visible = not intro_active
	if pouch_canvas != null:
		pouch_canvas.modulate.a = 1.0
	if nearby_panel != null and nearby_label != null:
		var ng := get_nearby_guide_text()
		if not debug_mode:
			# Sprint 29 (29): 플레이 모드 — 여러 줄 설명문 대신 첫 줄만 짧게(기본 58자) 보여준다
			ng = user_mode_text(ng)
			var first_line := ng
			var nl_pos := first_line.find("\n")
			if nl_pos != -1:
				first_line = first_line.substr(0, nl_pos)
			var max_ch := int(balance.get_value("play_notify", "nearby_chars_play", 58))
			if first_line.length() > max_ch:
				first_line = first_line.substr(0, max_ch - 1) + "…"
			ng = first_line
		nearby_panel.visible = ng != ""
		if debug_mode:
			nearby_panel.size = Vector2(640, 150)
			nearby_label.position = Vector2(16, 10)
			nearby_label.size = Vector2(608, 130)
			nearby_label.add_theme_font_size_override("font_size", 15)
		else:
			nearby_panel.size = Vector2(640, 44)
			nearby_label.position = Vector2(16, 8)
			nearby_label.size = Vector2(608, 28)
			nearby_label.add_theme_font_size_override("font_size", 15)
		if ng != "":
			nearby_label.text = ng
	if btn_worldmap != null:
		btn_worldmap.text = "월드맵 (M)" if debug_mode else "월드맵"
		for wi in range(get_region_count()):
			if wi != region_idx and can_sail_to(wi):
				btn_worldmap.text = "월드맵 (출항 가능!)" if debug_mode else "월드맵 · 출항 가능!"
				break
	if btn_codex != null:
		btn_codex.text = "이야기 도감 (K)" if debug_mode else "이야기 도감"
	if island_entry_panel != null:
		var entry_on := island_entry_timer > 0.0
		island_entry_panel.visible = entry_on
		if guide_label != null:
			guide_label.visible = not entry_on
		if banner_label != null:
			banner_label.visible = not entry_on
	if guide_label != null:
		var th := get_tutorial_hint()
		if not debug_mode:
			th = user_mode_text(th)
		if th != "":
			if tutorial_step == 0:
				guide_label.text = "목표: 해가 지기 전에 성벽을 쌓고 백성을 모으세요\n" + th
			else:
				guide_label.text = th
		else:
			guide_label.text = ""
	if banner_label != null:
		if banner_override_timer > 0.0 and banner_override_text != "":
			banner_label.text = banner_override_text if debug_mode else user_mode_text(banner_override_text)
		elif phase == Phase.DUSK_WARNING:
			var ri := get_dusk_return_info()
			if debug_mode:
				banner_label.text = "해질녘! 본진까지 %dpx — %s(%dpx %s)로 귀환하세요." % [int(absf(king_x)), str(ri["label"]), int(ri["dist"]), str(ri["dir"])]
				if is_king_exposed_at_night():
					banner_label.text = "⚠ 해질녘 성벽 밖! 밤이 오면 위험이 커집니다 — %s로 귀환하세요" % str(ri["label"])
			else:
				banner_label.text = "해질녘! 해가 지기 전에 본진이나 가까운 이정표로 돌아가세요"
				if is_king_exposed_at_night():
					banner_label.text = "⚠ 해질녘 성벽 밖! 밤이 오기 전에 서둘러 돌아가세요"
		elif phase == Phase.DAWN_SUMMARY:
			banner_label.text = last_dawn_summary if debug_mode else "새벽이 밝았습니다 — 오늘도 마을을 지켜냈습니다"
		elif has_sapsal and (phase == Phase.DAY or phase == Phase.DUSK_WARNING) and not is_region_cleared():
			banner_label.text = get_sapsal_warning()
		elif phase == Phase.DAY and day > 1 and is_blood_moon_eve(day):
			banner_label.text = "☾ 내일 밤 붉은 달이 뜹니다 — 까마귀 떼가 하늘을 덮습니다. 방어를 준비하세요!"
		elif general_present and str(general.get("bubble", "")) != "":
			banner_label.text = "[%s] %s" % [general["name"], general["bubble"]]
		elif phase == Phase.DAY and is_blood_moon_night(day):
			banner_label.text = "오늘 밤 붉은 달이 뜱니다 — 방어를 강화하세요!"
		elif phase == Phase.DAY and is_rest_day(day):
			banner_label.text = "휴식일 — 오늘 밤 도깨비가 줄어듭니다."
		elif morale_timer > 0.0:
			banner_label.text = "성황당 사기 충천! (남은 시간 %.0f초)" % morale_timer
		else:
			banner_label.text = ""
		if banner_label.text != "" and not debug_mode:
			banner_label.text = user_mode_text(banner_label.text)
	_update_event_message_layout()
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
		var mc_s: Dictionary = _mount_cfg()
		var scost := float(mc_s.get("skill_stamina_cost", 20.0))
		btn_special.disabled = mount_stamina < scost or mount_special_cd > 0.0
		btn_special.text = "탈것 특수능력: %s" % str(mc_s.get("special", "특수능력"))
		if mount_special_cd > 0.0:
			btn_special.text += " (%.1f초)" % mount_special_cd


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
	tv.offset_left = -520.0
	tv.offset_right = 520.0
	tv.offset_top = -320.0
	tv.offset_bottom = 320.0
	tv.add_child(_make_label("킹덤오브조선", 52, Color(1.0, 0.92, 0.68), true))
	tv.add_child(_make_label("세자의 조선 뱃길 지키기 — 낮에는 엽전을 모으고, 밤에는 귀문을 막아내세요", 19, Color(0.90, 0.92, 0.96)))
	title_intro_label = _make_label(get_title_intro_text(), 17, Color(0.94, 0.90, 0.78))
	title_intro_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_intro_label.custom_minimum_size = Vector2(960, 0)
	tv.add_child(title_intro_label)
	roadmap_label = _make_label(get_campaign_roadmap_text(), 15, Color(0.98, 0.82, 0.48))
	roadmap_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	roadmap_label.custom_minimum_size = Vector2(960, 0)
	tv.add_child(roadmap_label)
	tv.add_child(_make_label("광활한 섬 탐험 · 조선소와 판옥선 수리 · 섬 월드맵(M) · 밤 횃불", 15, Color(0.82, 0.88, 0.72)))
	tv.add_child(_make_label(" ", 6, Color(1, 1, 1)))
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
	btn_next_region.pressed.connect(_on_result_primary_pressed)
	rv.add_child(btn_next_region)
	btn_continue_explore = Button.new()
	btn_continue_explore.text = "계속 탐험하기 (배 수리·탐험)"
	btn_continue_explore.custom_minimum_size = Vector2(400, 58)
	btn_continue_explore.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_style_button(btn_continue_explore, Color(0.16, 0.22, 0.30, 0.95), Color(0.60, 0.80, 0.96))
	btn_continue_explore.add_theme_font_size_override("font_size", 20)
	btn_continue_explore.pressed.connect(func() -> void:
		unlock_audio()
		continue_after_victory()
	)
	rv.add_child(btn_continue_explore)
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

	_setup_world_map_ui()
	_setup_story_codex_ui()
	_setup_island_entry_ui()
	_setup_intro_ui()


func _setup_world_map_ui() -> void:
	# ---------- Sprint 13: 섬 월드맵 오버레이 ----------
	world_map_overlay = Control.new()
	world_map_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	world_map_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	hud_layer.add_child(world_map_overlay)
	var wm_dim := ColorRect.new()
	wm_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	wm_dim.color = Color(0.03, 0.05, 0.08, 0.82)
	wm_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	world_map_overlay.add_child(wm_dim)
	var wm_panel := Panel.new()
	wm_panel.anchor_left = 0.5
	wm_panel.anchor_right = 0.5
	wm_panel.anchor_top = 0.5
	wm_panel.anchor_bottom = 0.5
	wm_panel.offset_left = -590.0
	wm_panel.offset_right = 590.0
	wm_panel.offset_top = -345.0
	wm_panel.offset_bottom = 345.0
	var wm_sb := StyleBoxFlat.new()
	wm_sb.bg_color = Color(0.06, 0.10, 0.14, 0.96)
	wm_sb.border_width_left = 3
	wm_sb.border_width_right = 3
	wm_sb.border_width_top = 3
	wm_sb.border_width_bottom = 3
	wm_sb.border_color = Color(0.85, 0.70, 0.40)
	wm_sb.corner_radius_top_left = 18
	wm_sb.corner_radius_top_right = 18
	wm_sb.corner_radius_bottom_left = 18
	wm_sb.corner_radius_bottom_right = 18
	wm_panel.add_theme_stylebox_override("panel", wm_sb)
	world_map_overlay.add_child(wm_panel)
	world_map_title_label = _make_label("조선 팔도 뱃길 — 섬 월드맵", 26, Color(1.0, 0.92, 0.70))
	world_map_title_label.position = Vector2(0, 12)
	world_map_title_label.size = Vector2(1180, 34)
	world_map_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wm_panel.add_child(world_map_title_label)
	world_map_canvas = WorldMapCanvas.new()
	world_map_canvas.position = Vector2(30, 54)
	world_map_canvas.size = Vector2(1120, 520)
	world_map_canvas.font = KOREAN_FONT
	world_map_canvas.island_pressed.connect(_on_world_map_island_pressed)
	wm_panel.add_child(world_map_canvas)
	world_map_summary_label = _make_label("", 15, Color(0.88, 0.92, 0.96))
	world_map_summary_label.position = Vector2(30, 576)
	world_map_summary_label.size = Vector2(540, 66)
	world_map_summary_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	world_map_summary_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	world_map_summary_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wm_panel.add_child(world_map_summary_label)
	# Sprint 22: 출발 전 승선 명단(직업별 인원) 확인 UI
	boarding_label = _make_label("", 15, Color(1.0, 0.90, 0.62))
	boarding_label.position = Vector2(590, 576)
	boarding_label.size = Vector2(560, 66)
	boarding_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	boarding_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	boarding_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wm_panel.add_child(boarding_label)
	var wm_close := Button.new()
	wm_close.text = "닫기 (M)"
	wm_close.position = Vector2(490, 644)
	wm_close.size = Vector2(200, 40)
	_style_button(wm_close)
	wm_close.add_theme_font_size_override("font_size", 18)
	wm_close.pressed.connect(close_world_map)
	wm_panel.add_child(wm_close)
	world_map_overlay.visible = false


func _setup_story_codex_ui() -> void:
	# Sprint 35: 이야기 조각 6종 도감 오버레이 — 버튼/단축키 K로 열고 닫기·Esc 닫기. 닫힘 상태 비용 0
	story_codex_overlay = Control.new()
	story_codex_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	story_codex_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	hud_layer.add_child(story_codex_overlay)
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.03, 0.04, 0.07, 0.80)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	story_codex_overlay.add_child(dim)
	var panel := Panel.new()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = -480.0
	panel.offset_right = 480.0
	panel.offset_top = -300.0
	panel.offset_bottom = 300.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.06, 0.09, 0.96)
	sb.border_width_left = 3
	sb.border_width_right = 3
	sb.border_width_top = 3
	sb.border_width_bottom = 3
	sb.border_color = Color(0.85, 0.70, 0.40)
	sb.corner_radius_top_left = 18
	sb.corner_radius_top_right = 18
	sb.corner_radius_bottom_left = 18
	sb.corner_radius_bottom_right = 18
	panel.add_theme_stylebox_override("panel", sb)
	story_codex_overlay.add_child(panel)
	var title := _make_label("이야기 조각 도감", 26, Color(1.0, 0.92, 0.70))
	title.position = Vector2(0, 10)
	title.size = Vector2(960, 34)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(title)
	story_codex_progress_label = _make_label("수집 0/6", 17, Color(0.96, 0.86, 0.56))
	story_codex_progress_label.position = Vector2(0, 44)
	story_codex_progress_label.size = Vector2(960, 24)
	story_codex_progress_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(story_codex_progress_label)
	story_codex_list = GridContainer.new()
	story_codex_list.columns = 2
	story_codex_list.position = Vector2(24, 78)
	story_codex_list.size = Vector2(912, 452)
	story_codex_list.add_theme_constant_override("h_separation", 12)
	story_codex_list.add_theme_constant_override("v_separation", 10)
	panel.add_child(story_codex_list)
	story_codex_close_btn = Button.new()
	story_codex_close_btn.text = "닫기 (Esc)"
	story_codex_close_btn.position = Vector2(380, 544)
	story_codex_close_btn.size = Vector2(200, 40)
	_style_button(story_codex_close_btn)
	story_codex_close_btn.add_theme_font_size_override("font_size", 18)
	story_codex_close_btn.pressed.connect(close_story_codex)
	panel.add_child(story_codex_close_btn)
	story_codex_overlay.visible = false


func _setup_island_entry_ui() -> void:
	# Sprint 35: 섬 진입 안내 패널(상단 중앙, 배너·힌트 자리를 잠시 대체) — island_desc · unlock_features 표시
	island_entry_panel = Panel.new()
	island_entry_panel.anchor_left = 0.5
	island_entry_panel.anchor_right = 0.5
	island_entry_panel.offset_left = -430.0
	island_entry_panel.offset_right = 430.0
	island_entry_panel.offset_top = 120.0
	island_entry_panel.offset_bottom = 226.0
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.06, 0.09, 0.88)
	sb.border_width_left = 2
	sb.border_width_right = 2
	sb.border_width_top = 2
	sb.border_width_bottom = 2
	sb.border_color = Color(0.92, 0.76, 0.40)
	sb.corner_radius_top_left = 12
	sb.corner_radius_top_right = 12
	sb.corner_radius_bottom_left = 12
	sb.corner_radius_bottom_right = 12
	island_entry_panel.add_theme_stylebox_override("panel", sb)
	island_entry_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	island_entry_panel.visible = false
	hud_layer.add_child(island_entry_panel)
	island_entry_title_label = _make_label("", 17, Color(1.0, 0.90, 0.56))
	island_entry_title_label.position = Vector2(12, 6)
	island_entry_title_label.size = Vector2(836, 24)
	island_entry_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	island_entry_panel.add_child(island_entry_title_label)
	island_entry_detail_label = _make_label("", 12, Color(0.92, 0.94, 0.90))
	island_entry_detail_label.position = Vector2(12, 30)
	island_entry_detail_label.size = Vector2(836, 68)
	island_entry_detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	island_entry_detail_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	island_entry_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	island_entry_detail_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	island_entry_panel.add_child(island_entry_detail_label)


func _hide_overlays() -> void:
	if title_overlay != null:
		title_overlay.visible = false
	if result_overlay != null:
		result_overlay.visible = false
	if world_map_overlay != null:
		world_map_overlay.visible = false
	world_map_open = false
	story_codex_open = false
	if story_codex_overlay != null:
		story_codex_overlay.visible = false


func _show_title_overlay() -> void:
	if title_overlay == null:
		return
	title_overlay.visible = true
	if result_overlay != null:
		result_overlay.visible = false
	if world_map_overlay != null:
		world_map_overlay.visible = false
	if btn_continue != null:
		btn_continue.disabled = not has_save()
	if title_intro_label != null:
		title_intro_label.text = get_title_intro_text()
	if roadmap_label != null:
		roadmap_label.text = get_campaign_roadmap_text()


func _show_result_overlay(victory: bool) -> void:
	if result_overlay == null:
		return
	title_overlay.visible = false
	result_overlay.visible = true
	if victory:
		result_title_label.text = "%s 클리어!" % str(_get_region().get("island_name", "섬"))
		result_title_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.45))
		if btn_restart != null:
			btn_restart.text = "다시 시작"
		var regions: Array = balance.data.get("regions", [])
		var has_next := region_idx + 1 < regions.size()
		var next_txt := ""
		if has_next:
			if is_ship_repaired():
				next_txt = "판옥선 수리 완료! 월드맵을 열고 다음 섬으로 출항하세요."
			else:
				next_txt = "조선소(동쪽 포구)에서 판옥선을 수리하면 월드맵으로 다음 섬에 출항할 수 있습니다."
		else:
			next_txt = "모든 섬의 귀문을 봉인했습니다! 승리의 세자!"
		result_stats_label.text = "%s 클리어 — %d일차 · 도깨비 처치 %d · 남은 엽전 %d · 본진 %d단계\n%s" % [
			str(_get_region().get("name", "섬")), day, total_dokkaebi_defeated, king_coins, get_town_tier(), next_txt
		]
		if btn_next_region != null:
			if has_next:
				btn_next_region.visible = true
				btn_next_region.text = "월드맵 열기 (출항) →" if is_ship_repaired() else "계속 탐험 — 조선소에서 배 수리"
			else:
				btn_next_region.visible = is_ship_repaired()
				btn_next_region.text = "월드맵 열기"
		if btn_continue_explore != null:
			btn_continue_explore.visible = has_next and is_ship_repaired()
	else:
		result_title_label.text = get_game_over_title()
		result_title_label.add_theme_color_override("font_color", Color(1.0, 0.46, 0.42))
		var kind_txt := ""
		if game_over_kind == "collapse":
			kind_txt = "마을에 직업 백성이 하나도 남지 않았고, 다시 일으킬 방랑자도 엽전도 없습니다."
		elif game_over_kind == "seal":
			kind_txt = "어보가 귀문 너머로 사라졌습니다. 어보를 잃으면 조선을 되찾을 수 없습니다."
		result_stats_label.text = "%s\n%s\n도달: %d일차 · 처치한 도깨비 %d · 남은 엽전 %d\n[다시 시작]을 누르면 제1단계 유배도 1일차부터 새로 시작합니다." % [game_over_reason, kind_txt, day, total_dokkaebi_defeated, king_coins]
		if btn_restart != null:
			btn_restart.text = "다시 시작 — 유배도 1일차부터"
			btn_restart.visible = true
		if btn_next_region != null:
			btn_next_region.visible = false
		if btn_continue_explore != null:
			btn_continue_explore.visible = false


func _setup_intro_ui() -> void:
	# Sprint 24: 인트로 연출용 HUD (본진 시작 전 4단계 스토리 · 건너뛰기 버튼)
	# Sprint 31 (38번): 자동 넘김 대신 [넘어가기 ▶] 주 버튼(마지막 4장면은 [시작하기 ▶]) + 전체 건너뛰기 보조 버튼 · Enter/Space로도 넘어가기
	# Sprint 36A + v4: 하단 텍스트 1.5배(제목 33 · 본문 26 · 안내 21) · 스토리 패널 970×124(화면 높이 17.2% ≤ 18%) · 배경 #14101F 72% + 양끝 등불 장식
	intro_dim = ColorRect.new()
	intro_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	intro_dim.color = Color(0.0, 0.0, 0.0, 0.0)
	intro_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	intro_dim.visible = false
	hud_layer.add_child(intro_dim)
	var panel := Panel.new()
	panel.name = "IntroPanel"
	panel.position = Vector2(INTRO_PANEL_X, 720.0 - INTRO_PANEL_BOTTOM_MARGIN - INTRO_PANEL_H)
	panel.size = Vector2(INTRO_PANEL_W, INTRO_PANEL_H)
	var psb := StyleBoxFlat.new()
	psb.bg_color = Color(TOKEN_PANEL_BG.r, TOKEN_PANEL_BG.g, TOKEN_PANEL_BG.b, INTRO_PANEL_ALPHA)
	psb.border_width_left = 2
	psb.border_width_right = 2
	psb.border_width_top = 2
	psb.border_width_bottom = 2
	psb.border_color = Color(TOKEN_GOLD.r, TOKEN_GOLD.g, TOKEN_GOLD.b, 0.90)
	psb.corner_radius_top_left = 12
	psb.corner_radius_top_right = 12
	psb.corner_radius_bottom_left = 12
	psb.corner_radius_bottom_right = 12
	psb.content_margin_left = 44.0
	psb.content_margin_right = 44.0
	psb.content_margin_top = 14.0
	psb.content_margin_bottom = 14.0
	panel.add_theme_stylebox_override("panel", psb)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.visible = false
	panel.name = "IntroPanel"
	intro_dim.add_child(panel)
	intro_dim.set_meta("panel", panel)
	# 패널 양끝 등불 장식
	intro_decor = PanelLanternDecor.new()
	intro_decor.name = "IntroPanelLanterns"
	intro_decor.position = Vector2.ZERO
	intro_decor.size = Vector2(INTRO_PANEL_W, INTRO_PANEL_H)
	panel.add_child(intro_decor)
	# 제목(장면 제목 · 장면 n/6) — 화면 상단 중앙 월페이퍼 캡션(패널 밖)
	intro_title_label = _make_label("", INTRO_TITLE_FONT, Color(TOKEN_GOLD.r, TOKEN_GOLD.g, TOKEN_GOLD.b), true)
	intro_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro_title_label.position = Vector2(285, 14)
	intro_title_label.size = Vector2(710, 42)
	intro_title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	intro_dim.add_child(intro_title_label)
	# 본문(스토리 텍스트) — 패널 안, 26px · 자동 줄바꿈 · 줄간격 3 · 세로 중앙
	intro_text_label = _make_label("", INTRO_BODY_FONT, INTRO_TEXT_COLOR)
	intro_text_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	intro_text_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	intro_text_label.position = Vector2(44, 14)
	intro_text_label.size = Vector2(882, 96)
	intro_text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro_text_label.add_theme_constant_override("line_spacing", 3)
	panel.add_child(intro_text_label)
	# 조작 안내 — 상단 중앙(점 아래), 21px
	intro_hint_label = _make_label("", INTRO_HINT_FONT, Color(0.86, 0.90, 0.96))
	intro_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro_hint_label.position = Vector2(290, 78)
	intro_hint_label.size = Vector2(700, 26)
	intro_hint_label.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.10, 0.85))
	intro_hint_label.add_theme_constant_override("outline_size", 4)
	intro_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	intro_dim.add_child(intro_hint_label)
	# 주 버튼: 다음 장면으로 넘어가기 (마지막 장면은 '시작하기') — 패널 오른쪽 옆 큰 금빛 버튼
	btn_intro_next = Button.new()
	btn_intro_next.name = "IntroNextButton"
	btn_intro_next.text = "넘어가기 ▶"
	btn_intro_next.position = Vector2(1020, 720.0 - INTRO_PANEL_BOTTOM_MARGIN - INTRO_PANEL_H + 31.0)
	btn_intro_next.size = Vector2(236, 62)
	_style_button(btn_intro_next, Color(0.38, 0.27, 0.08, 0.98), Color(1.0, 0.86, 0.40))
	btn_intro_next.add_theme_font_size_override("font_size", INTRO_NEXT_BTN_FONT)
	btn_intro_next.add_theme_color_override("font_color", Color(1.0, 0.94, 0.72))
	btn_intro_next.add_theme_color_override("font_hover_color", Color(1.0, 0.98, 0.86))
	btn_intro_next.add_theme_color_override("font_pressed_color", Color(1.0, 0.90, 0.60))
	btn_intro_next.pressed.connect(func() -> void:
		advance_intro()
	)
	intro_dim.add_child(btn_intro_next)
	# 보조 버튼: 전체 건너뛰기 (Esc) — 화면 우상단, 언제든 인트로 즉시 종료 + 보부상 엽전 2닢 1회 지급
	btn_intro_skip = Button.new()
	btn_intro_skip.text = "전체 건너뛰기 (Esc)"
	btn_intro_skip.position = Vector2(1034, 14)
	btn_intro_skip.size = Vector2(232, 42)
	_style_button(btn_intro_skip, Color(0.16, 0.20, 0.28, 0.95), Color(0.72, 0.82, 0.94))
	btn_intro_skip.add_theme_font_size_override("font_size", INTRO_SKIP_BTN_FONT)
	btn_intro_skip.pressed.connect(func() -> void:
		skip_intro()
	)
	intro_dim.add_child(btn_intro_skip)


func _intro_hud_nodes() -> Array:
	return [hud_top_bg, hud_label, status_label, job_hud_label, stage_hud_label, guide_label, banner_panel, banner_label, seal_alert_label, pool_label, notify_panel, notify_label, hidden_hud_label, drop_gesture_label, jade_panel, res_panel, pouch_canvas, speed_label, stamina_bar, debug_label, explore_label, nearby_panel, btn_drop, btn_mute, btn_volume, btn_worldmap, btn_codex, btn_dev, btn_action, btn_promote, btn_squad, btn_special]


func get_intro_panel_rect() -> Rect2:
	# Sprint 36A + v4: 스토리 패널의 화면 좌표(논리 1280×720 기준) — 좌하단 970×124(화면 높이의 17.2% ≤ 18%)
	return Rect2(INTRO_PANEL_X, 720.0 - INTRO_PANEL_BOTTOM_MARGIN - INTRO_PANEL_H, INTRO_PANEL_W, INTRO_PANEL_H)


func get_design_tokens() -> Dictionary:
	# Sprint 36A + v4: 디자인 가이드 v4 팔레트 토큰 (한 장면 한 색온도)
	return {
		"hanji_top": TOKEN_HANJI_TOP, "hanji_bot": TOKEN_HANJI_BOT,
		"night_top": TOKEN_NIGHT_TOP, "night_bot": TOKEN_NIGHT_BOT,
		"lantern_gold": TOKEN_GOLD, "gate_purple": TOKEN_PURPLE,
		"panel_bg": TOKEN_PANEL_BG, "panel_alpha": INTRO_PANEL_ALPHA,
	}


func get_intro_text_metrics() -> Dictionary:
	# Sprint 36A: 인트로·스토리 하단 텍스트 1.5배 근거(현재 px → 1.5배 px, 정수 반올림 포함)
	return {
		"scale": INTRO_TEXT_SCALE,
		"title_base": INTRO_TITLE_FONT_BASE, "title": INTRO_TITLE_FONT,
		"body_base": INTRO_BODY_FONT_BASE, "body": INTRO_BODY_FONT,
		"hint_base": INTRO_HINT_FONT_BASE, "hint": INTRO_HINT_FONT,
		"next_btn_base": INTRO_NEXT_BTN_FONT_BASE, "next_btn": INTRO_NEXT_BTN_FONT,
		"skip_btn_base": INTRO_SKIP_BTN_FONT_BASE, "skip_btn": INTRO_SKIP_BTN_FONT,
		"body_round_note": "17x1.5=25.5 → 26 (0.5px 올림)",
		"skip_round_note": "15x1.5=22.5 → 23 (0.5px 올림)",
		"panel_rect": get_intro_panel_rect(),
		"ground_y": INTRO_GROUND_Y,
	}


func get_intro_text_overflow_report() -> Dictionary:
	# Sprint 36A-fix: 인트로 전 장면(1~6) 실제 렌더링 폰트·줄바꿈(TextServer)·패널 폭/높이로 잘림 0 검증
	var report := {"ok": true, "rows": [], "max_lines": 0, "avail_w": 0.0, "avail_h": 0.0}
	if intro_text_label == null:
		report["ok"] = false
		return report
	var font: Font = intro_text_label.get_theme_font("font")
	var fs: int = intro_text_label.get_theme_font_size("font_size")
	var spacing := float(intro_text_label.get_theme_constant("line_spacing"))
	var avail_w := intro_text_label.size.x
	var avail_h := intro_text_label.size.y
	var lh := float(font.get_height(fs))
	var max_lines := maxi(1, int(floor((avail_h + spacing) / maxf(1.0, lh + spacing))))
	var rows: Array = []
	for st in get_intro_steps():
		var bt := str(st.get("text", ""))
		var tp := TextParagraph.new()
		tp.add_string(bt, font, fs)
		tp.width = avail_w
		tp.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
		var lines := maxi(1, tp.get_line_count())
		var max_line_w := 0.0
		for li in range(tp.get_line_count()):
			max_line_w = maxf(max_line_w, tp.get_line_size(li).x)
		var need_h := lh * float(lines) + spacing * float(maxi(0, lines - 1))
		var ok: bool = lines <= max_lines and max_line_w <= avail_w + 0.5 and need_h <= avail_h + 0.5
		if not ok:
			report["ok"] = false
		rows.append({"scene": str(st.get("scene", "")), "lines": lines, "max_line_w": max_line_w, "need_h": need_h, "avail_w": avail_w, "avail_h": avail_h, "ok": ok})
	report["rows"] = rows
	report["max_lines"] = max_lines
	report["avail_w"] = avail_w
	report["avail_h"] = avail_h
	return report


func get_intro_scene_cast(scene: String) -> Array:
	# Sprint 36A: 장면별 등장 캐릭터(그리기 함수가 실제로 호출하는 스프라이트/실루엣 목록)
	match scene:
		"peaceful_palace":
			return ["king", "child_prince"]
		"rebellion_exile":
			return ["king_rebel", "child_prince", "rebels"]
		"hanyang_ruins":
			return ["usurper", "dokkaebi"]
		"general_seal":
			return ["general", "archer"]
		"exile_shore":
			return ["general_silhouette", "prince", "archer"]
		_:
			return ["prince", "archer", "builder", "peddler_bundle"]


func get_event_message_style() -> Dictionary:
	# Sprint 36A: 게임 중 이벤트 메시지(배너·알림) 1.5배 + 반투명 어두운 패널 스타일·대조 계산용
	return {
		"scale": 1.5,
		"banner_font_base": EVENT_BANNER_FONT_BASE, "banner_font": EVENT_BANNER_FONT,
		"notify_font_base": EVENT_NOTIFY_FONT_BASE, "notify_font": EVENT_NOTIFY_FONT,
		"panel_bg": EVENT_PANEL_BG, "panel_border": EVENT_PANEL_BORDER, "notify_border": EVENT_NOTIFY_BORDER,
		"banner_text": Color(1.0, 0.85, 0.45), "notify_text": Color(1.0, 0.95, 0.74),
		"banner_pad_x": EVENT_BANNER_PAD_X, "banner_pad_y": EVENT_BANNER_PAD_Y,
		"notify_pad_x": EVENT_NOTIFY_PAD_X, "notify_pad_y": EVENT_NOTIFY_PAD_Y,
		"banner_line_spacing": EVENT_BANNER_LINE_SPACING, "notify_line_spacing": EVENT_NOTIFY_LINE_SPACING,
		"max_width": EVENT_PANEL_MAX_W, "stack_top": EVENT_STACK_TOP,
		"day_bg": Color(0.55, 0.70, 0.86), "night_bg": Color(0.05, 0.07, 0.16),
	}


func _wcag_luminance(c: Color) -> float:
	var r := c.r / 12.92 if c.r <= 0.03928 else pow((c.r + 0.055) / 1.055, 2.4)
	var g := c.g / 12.92 if c.g <= 0.03928 else pow((c.g + 0.055) / 1.055, 2.4)
	var b := c.b / 12.92 if c.b <= 0.03928 else pow((c.b + 0.055) / 1.055, 2.4)
	return 0.2126 * r + 0.7152 * g + 0.0722 * b


func get_wcag_contrast(c1: Color, c2: Color) -> float:
	var l1 := _wcag_luminance(c1)
	var l2 := _wcag_luminance(c2)
	return (maxf(l1, l2) + 0.05) / (minf(l1, l2) + 0.05)


func get_event_message_contrast(bg_under: Color, text_col: Color) -> float:
	# 패널(반투명)을 대표 배경색 위에 합성한 실제 표시 배경으로 대비 계산
	var bg := EVENT_PANEL_BG
	var shown := Color(
		bg_under.r * (1.0 - bg.a) + bg.r * bg.a,
		bg_under.g * (1.0 - bg.a) + bg.g * bg.a,
		bg_under.b * (1.0 - bg.a) + bg.b * bg.a,
		1.0)
	return get_wcag_contrast(text_col, shown)


func _show_intro_ui() -> void:
	if intro_dim == null:
		return
	intro_dim.visible = true
	var panel: Control = intro_dim.get_meta("panel") if intro_dim.has_meta("panel") else null
	if panel != null:
		panel.visible = true
	for n in _intro_hud_nodes():
		if n != null:
			n.visible = false
		if n is Button:
			(n as Button).disabled = true
	if event_decor != null:
		event_decor.visible = false


func _hide_intro_ui() -> void:
	if intro_dim == null:
		return
	intro_dim.visible = false
	var panel: Control = intro_dim.get_meta("panel") if intro_dim.has_meta("panel") else null
	if panel != null:
		panel.visible = false
	for n in _intro_hud_nodes():
		if n != null:
			n.visible = true
		if n is Button:
			(n as Button).disabled = false
	# Sprint 36A: 이벤트 메시지 패널은 숨김 상태로 시작하고, 메시지가 있을 때만 _update_event_message_layout()가 띄운다
	if banner_panel != null:
		banner_panel.visible = false
	if notify_panel != null:
		notify_panel.visible = false
	if notify_label != null:
		notify_label.visible = false
	if banner_label != null:
		banner_label.text = ""
	if event_decor != null:
		event_decor.visible = false


func get_intro_steps() -> Array:
	var cfg: Dictionary = balance.data.get("intro_flow", {}) if balance.data.get("intro_flow", {}) is Dictionary else {}
	var st: Variant = cfg.get("steps", [])
	return st if st is Array else []


func is_intro_active() -> bool:
	return intro_active


func get_intro_current_step() -> Dictionary:
	var steps := get_intro_steps()
	if intro_step_index >= 0 and intro_step_index < steps.size() and steps[intro_step_index] is Dictionary:
		return steps[intro_step_index]
	return {}


func begin_intro() -> void:
	# Sprint 24: 새 게임 시작 인트로 — 활잡이의 한양 → 세자 상봉 → 보부상 엽전 지원 → 본진 진입
	# Sprint 31 (38번): 장면은 자동으로 넘어가지 않는다 — 플레이어가 [넘어가기]/Enter/Space로 넘긴다
	var steps := get_intro_steps()
	intro_completed = false
	intro_reward_granted = 0
	intro_step_index = 0
	intro_time = 0.0
	intro_step_elapsed = 0.0
	intro_advance_timer = 0.0
	intro_caption_shown = -1
	if steps.is_empty():
		finish_intro(false)
		return
	intro_active = true
	intro_step_timer = float((steps[0] as Dictionary).get("sec", 3.0))
	intro_dim_refresh()
	_refresh_intro_advance_button()
	_show_intro_ui()
	play_sfx("gong_dawn")
	play_bgm_phase_for_intro()


func intro_dim_refresh() -> void:
	var step := get_intro_current_step()
	if step.is_empty():
		return
	var total := get_intro_steps().size()
	if intro_title_label != null:
		intro_title_label.text = "%s  ·  장면 %d/%d" % [str(step.get("title", "")), intro_step_index + 1, total]
	intro_caption_text = ""
	if intro_text_label != null:
		intro_text_label.text = ""
	var flow_cfg: Dictionary = balance.data.get("intro_flow", {}) if balance.data.get("intro_flow", {}) is Dictionary else {}
	if intro_hint_label != null:
		intro_hint_label.text = str(flow_cfg.get("advance_hint", "Enter · Space · 넘어가기 버튼으로 다음 장면 · Esc/전체 건너뛰기로 바로 본진"))
	_refresh_intro_advance_button()
	intro_caption_shown = -1
	_update_intro_caption()


func get_intro_total_sec() -> float:
	# Sprint 30 (32번): 인트로 전체 재생 시간(장면 sec 합)
	var total := 0.0
	for st in get_intro_steps():
		if st is Dictionary:
			total += float((st as Dictionary).get("sec", 0.0))
	return total


func _intro_ease_out(p: float) -> float:
	var c := clampf(p, 0.0, 1.0)
	return 1.0 - pow(1.0 - c, 3.0)


func _intro_ease_in_out(p: float) -> float:
	var c := clampf(p, 0.0, 1.0)
	return c * c * (3.0 - 2.0 * c)


func is_intro_manual_advance() -> bool:
	# Sprint 31 (38번): 인트로 수동 넘기기 설정 (기본 true — 자동으로 넘어가지 않는다)
	return bool(balance.get_value("intro_flow", "manual_advance", true))


func is_intro_last_step() -> bool:
	return intro_step_index >= get_intro_steps().size() - 1


func is_intro_step_settled() -> bool:
	# 장면 연출(패닝·이동·타이핑·불티)이 끝나 마지막 상태에서 다음 입력을 기다리는지
	var step := get_intro_current_step()
	if step.is_empty():
		return false
	return intro_step_elapsed >= maxf(0.1, float(step.get("sec", 3.0))) - 0.001


func get_intro_advance_label() -> String:
	# Sprint 31 (38번): 마지막 장면 버튼은 '시작하기' — 게임 진입을 분명히
	var cfg: Dictionary = balance.data.get("intro_flow", {}) if balance.data.get("intro_flow", {}) is Dictionary else {}
	if is_intro_last_step():
		return str(cfg.get("finish_label", "시작하기"))
	return str(cfg.get("advance_label", "넘어가기"))


func _refresh_intro_advance_button() -> void:
	if btn_intro_next == null:
		return
	btn_intro_next.text = "%s ▶" % get_intro_advance_label()


func _update_intro_advance_button() -> void:
	if btn_intro_next == null:
		return
	# 장면 연출이 끝나(settled) 기다리는 중이면 버튼이 살짝 숨쉬듯 빛난다 — '이제 넘어갈 수 있다'는 신호
	if is_intro_step_settled():
		var pulse := 0.86 + 0.14 * absf(sin(anim_time * 4.2))
		btn_intro_next.modulate = Color(1.0, 1.0, 1.0, pulse)
	else:
		btn_intro_next.modulate = Color(1.0, 1.0, 1.0, 0.86)


func get_intro_stage_state() -> Dictionary:
	# Sprint 30 (32번): 현재 장면의 연출 타임라인 상태 (그리기·테스트 공용)
	# Sprint 31 (37·38번): 수동 넘기기 — sec 동안 연출 재생 후 마지막 상태 유지. 페이드 아웃은 [넘어가기] 전환 때만
	var step := get_intro_current_step()
	if step.is_empty():
		return {}
	var dur := maxf(0.1, float(step.get("sec", 3.0)))
	var el := clampf(intro_step_elapsed, 0.0, dur)
	var prog := el / dur
	var cam_from := float(step.get("cam_from", 0.0))
	var cam_to := float(step.get("cam_to", 0.0))
	var fi := float(step.get("fade_in", 0.0))
	var fo := float(step.get("fade_out", 0.0))
	var fade := 0.0
	if fi > 0.0 and el < fi:
		fade = 1.0 - el / fi
	var manual := is_intro_manual_advance()
	var advance_fade := 0.0
	if intro_advance_timer > 0.0 and intro_advance_sec > 0.0:
		advance_fade = clampf(1.0 - intro_advance_timer / intro_advance_sec, 0.0, 1.0)
	if not manual:
		if fo > 0.0 and (dur - el) < fo:
			fade = 1.0 - (dur - el) / fo
	fade = maxf(fade, advance_fade)
	var delay := float(step.get("caption_delay", 0.0))
	var type_sec := maxf(0.1, float(step.get("caption_type_sec", 1.0)))
	var reveal := clampf((el - delay) / type_sec, 0.0, 1.0)
	return {
		"prog": prog, "elapsed": el, "duration": dur,
		"cam_pan": lerpf(cam_from, cam_to, _intro_ease_in_out(prog)),
		"fade": clampf(fade, 0.0, 1.0),
		"caption_reveal": reveal,
		"total_sec": get_intro_total_sec(),
		"manual": manual,
		"settled": intro_step_elapsed >= dur - 0.001,
		"can_advance": intro_active and intro_advance_timer <= 0.0,
		"is_last": is_intro_last_step(),
		"advance_fade": advance_fade,
		"advance_label": get_intro_advance_label(),
	}


func _update_intro_caption() -> void:
	# Sprint 30 (32번): 자막은 장면 시작 뒤 caption_delay 만큼 지나 타자기처럼 한 글자씩 드러난다
	var step := get_intro_current_step()
	if step.is_empty():
		return
	var st := get_intro_stage_state()
	var full := str(step.get("text", ""))
	var n := int(round(float(full.length()) * float(st.get("caption_reveal", 0.0))))
	if n == intro_caption_shown:
		return
	intro_caption_shown = n
	intro_caption_text = full.substr(0, maxi(0, n))
	if intro_text_label != null:
		intro_text_label.text = intro_caption_text


func play_bgm_phase_for_intro() -> void:
	if is_headless_test:
		return
	_update_bgm_for_phase(true)


func _grant_intro_rewards() -> void:
	var total := 0
	for st in get_intro_steps():
		if st is Dictionary:
			total += int((st as Dictionary).get("reward_coins", 0))
	var remain := total - intro_reward_granted
	if remain > 0:
		var added := add_yeopjeon(remain)
		if added < remain:
			king_coins += remain - added
		intro_reward_granted = total


func _grant_intro_step_reward(step: Dictionary) -> void:
	# Sprint 32 (40번): 보상 엽전 2닢은 어느 장면이든 reward_coins>0인 장면을 마칠 때 지급(전체 합계 기준 — 스킵해도 1회만)
	if not step.is_empty() and int(step.get("reward_coins", 0)) > 0:
		_grant_intro_rewards()
		add_banner("보부상이 남긴 엽전 +%d닢" % int(step.get("reward_coins", 0)), 2.4)
		play_sfx("coin")


func _leave_intro_step() -> void:
	# Sprint 31 (38번): 현재 장면을 마치고 다음 장면으로 (마지막 장면 다음이면 finish_intro)
	var steps := get_intro_steps()
	var prev := get_intro_current_step()
	_grant_intro_step_reward(prev)
	intro_step_index += 1
	if intro_step_index >= steps.size():
		finish_intro(false)
		return
	intro_step_timer = float((steps[intro_step_index] as Dictionary).get("sec", 3.0))
	intro_step_elapsed = 0.0
	intro_advance_timer = 0.0
	intro_dim_refresh()


func advance_intro() -> bool:
	# Sprint 31 (38번): 플레이어가 [넘어가기] 버튼·Enter·Space를 누르면 다음 장면으로. 마지막 장면이면 게임 시작
	if not intro_active:
		return false
	if intro_advance_timer > 0.0:
		return false
	if is_intro_last_step():
		finish_intro(false)
		return true
	intro_advance_timer = maxf(0.01, intro_advance_sec)
	return true


func _step_intro(delta: float) -> void:
	intro_time += delta
	if intro_advance_timer > 0.0:
		# 넘어가기 전환: 짧게 페이드 아웃(advance_fade_sec)한 뒤 다음 장면으로
		intro_advance_timer = maxf(0.0, intro_advance_timer - delta)
		if intro_advance_timer <= 0.0:
			_leave_intro_step()
		return
	intro_step_elapsed += delta
	intro_step_timer -= delta
	_update_intro_caption()
	_update_intro_advance_button()
	if intro_step_timer <= 0.0 and not is_intro_manual_advance():
		# (설정으로 자동 넘김을 켠 경우만) 기존 자동 진행 유지
		_leave_intro_step()


func finish_intro(skipped: bool) -> void:
	if not intro_active and intro_completed:
		return
	_grant_intro_rewards()
	intro_active = false
	intro_completed = true
	intro_step_index = 0
	intro_step_timer = 0.0
	intro_step_elapsed = 0.0
	intro_advance_timer = 0.0
	intro_caption_text = ""
	intro_caption_shown = -1
	_hide_intro_ui()
	if skipped:
		add_banner(str(balance.get_value("intro_flow", "skip_banner", "인트로를 건너뛰었습니다 — 본진에서 바로 시작합니다")), 2.6)
	elif not is_headless_test:
		_announce_stage_start()
	_autosave("intro_done")


func skip_intro() -> bool:
	if not intro_active:
		return false
	finish_intro(true)
	return true


func start_new_game() -> void:
	unlock_audio()
	_init_world(0)
	game_started = true
	if not is_headless_test:
		_ensure_small_gate_guards()
		begin_intro()
	else:
		intro_completed = true
		_announce_stage_start()


func continue_game() -> void:
	unlock_audio()
	if load_game():
		game_started = true
		intro_active = false
		intro_completed = true
	else:
		_init_world(0)
		game_started = true
		intro_completed = true
		if not is_headless_test:
			_ensure_small_gate_guards()


func restart_game() -> void:
	unlock_audio()
	_init_world(0)
	intro_active = false
	intro_completed = true
	game_started = true
	if not is_headless_test:
		_ensure_small_gate_guards()
		_announce_stage_start()


func start_next_region() -> void:
	unlock_audio()
	var regions: Array = balance.data.get("regions", [])
	if region_idx + 1 < regions.size():
		if can_sail_to(region_idx + 1):
			sail_to_region(region_idx + 1)
			return
		if not is_ship_repaired():
			add_banner("판옥선을 먼저 수리해야 출항할 수 있습니다 (조선소, 4+4+4=12엽전)", 3.0)
		else:
			add_banner("이 섬의 귀문을 모두 봉인해야 다음 섬으로 출항할 수 있습니다", 3.0)
		game_started = true
		return
	game_started = true


# =========================================================
# Code-drawn Joseon Pixel-Art Rendering
# =========================================================
func _is_dev_nameplate_label(label: String) -> bool:
	# Sprint 29 (29): 개발용/수치 덤프성 이름표 — 플레이 모드에서는 그리지 않는다
	if label.contains("px") or label.contains("x=") or label.contains("HP") or label.contains("%") or label.contains("감속") or label.contains("보상:") or label.contains("기력/초") or label.contains("본진 ") or label.contains("잠김") or label.contains("다녀오는 중") or label.contains("돌아오는 중"):
		return true
	if label == "걷기" or label == "달리기" or label == "전력질주":
		return true
	return false


func _play_nameplate_allowed(x: float, label: String) -> bool:
	# Sprint 29 (29): 플레이 모드 이름표 규칙 — 세자 근처(기본 480px)만 · 개발용 수치 라벨 제외 · 화면당 최대 12개
	if debug_mode:
		return true
	var rad := float(balance.get_value("play_notify", "nameplate_radius", 480.0))
	if absf(x - king_x) > rad:
		return false
	if _is_dev_nameplate_label(label):
		return false
	return _play_nameplate_count < int(balance.get_value("play_notify", "nameplate_max", 12))


func _np_rect_hits_flat(x0: float, y0: float, x1: float, y1: float) -> bool:
	var fl := read_frame_np_flat
	var n := fl.size()
	var i := 0
	while i < n:
		if x0 < fl[i + 2] and x1 > fl[i] and y0 < fl[i + 3] and y1 > fl[i + 1]:
			return true
		i += 4
	return false


func _draw_nameplate(x: float, y: float, label: String, color: Color = Color(1, 1, 1)) -> void:
	if not _play_nameplate_allowed(x, label):
		return
	if not debug_mode:
		_play_nameplate_count += 1
	var font_size := 13
	var txt_size := KOREAN_FONT.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var w := txt_size.x + 12.0
	var rect := Rect2(x - w * 0.5, y - 16.0, w, 19.0)
	# Sprint 34D: 21px 대열 활잡이 이름표 겹침 0 — 이번 프레임에 이미 그린 '활잡이' 이름표와 겹치면 중복 숨김(근접 간격 대표 1개만)
	if label == "활잡이":
		for prev in read_frame_nameplates:
			if str(prev.get("label", "")) == "활잡이" and rect.intersects(prev["rect"] as Rect2):
				_read_stats_inc("nameplate_overlap_skip")
				return
	# Sprint 36A-fix: 이름표 겹침 회피 — 기본 위치가 겹칠 때만 위로 19px씩 비켜 쌓고, 4단까지도 겹치면 숨긴다(평면 float 배열 빠른 경로)
	var bx0 := rect.position.x
	var by0 := rect.position.y
	var bx1 := bx0 + rect.size.x
	var by1 := by0 + 19.0
	if _np_rect_hits_flat(bx0, by0, bx1, by1):
		var placed := false
		for off in [-19.0, -38.0, -57.0, 19.0]:
			var cy := by0 + float(off)
			if not _np_rect_hits_flat(bx0, cy, bx1, cy + 19.0):
				y += float(off)
				rect = Rect2(bx0, cy, w, 19.0)
				by0 = cy
				by1 = cy + 19.0
				placed = true
				break
		if not placed:
			_read_stats_inc("nameplate_overlap_skip")
			return
	read_frame_nameplates.append({"label": label, "x": x, "y": y, "w": w, "rect": rect})
	read_frame_nameplate_rects.append(rect)
	read_frame_np_flat.append(bx0)
	read_frame_np_flat.append(by0)
	read_frame_np_flat.append(bx1)
	read_frame_np_flat.append(by1)
	draw_rect(rect, Color(0.05, 0.06, 0.09, 0.72))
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


func _draw_jade_gem(pos: Vector2, r: float = 6.5) -> void:
	draw_colored_polygon(PackedVector2Array([
		Vector2(pos.x, pos.y - r), Vector2(pos.x + r * 0.72, pos.y), Vector2(pos.x, pos.y + r), Vector2(pos.x - r * 0.72, pos.y),
	]), Color(0.34, 0.92, 0.66))
	draw_rect(Rect2(pos.x - r * 0.28, pos.y - r * 0.34, r * 0.34, r * 0.34), Color(0.84, 1.0, 0.94))


func _draw_jade_pips(x: float, y: float, paid: int, total: int) -> void:
	# Sprint 19: 제단 옥 슬롯 — 빈 다이아 링 → 채워지면 옥 결정 (비용 슬롯 연출의 옥 버전)
	if total <= 0:
		return
	var need := maxi(0, total - paid)
	var affordable := get_total_jades() >= need
	var spacing := 15.0
	var start_x := x - float(total - 1) * spacing * 0.5
	for i in range(total):
		var px := start_x + float(i) * spacing
		if i < paid:
			_draw_jade_gem(Vector2(px, y), 6.5)
		else:
			var ring_col := Color(0.52, 0.96, 0.80) if affordable else Color(0.96, 0.40, 0.40)
			draw_arc(Vector2(px, y), 5.5, 0.0, TAU, 4, ring_col, 2.0)
	if paid > 0 or absf(king_x - x) < 220.0:
		var prog_col := Color(0.76, 1.0, 0.90) if affordable else Color(1.0, 0.45, 0.45)
		_draw_nameplate(x, y - 10.0, "옥 %d/%d" % [paid, total], prog_col)


# =========================================================
# Sprint 33 (디자인 v2 가독성 패스): 림라이트·접지 그림자·야간 밝기·반사 줄기 (Sprint 34 Fix: 캐릭터 뒤 검은 사각 외곽선 박스 제거)
# =========================================================
func _read_rim_col() -> Color:
	if phase == Phase.NIGHT:
		return READ_RIM_NIGHT
	if phase == Phase.DUSK_WARNING:
		return READ_RIM_DUSK
	if phase == Phase.DAWN_SUMMARY:
		return READ_RIM_DAWN
	return READ_RIM_DAY


func _read_shadow_col() -> Color:
	if phase == Phase.NIGHT:
		return READ_SHADOW_NIGHT
	if phase == Phase.DUSK_WARNING or phase == Phase.DAWN_SUMMARY:
		return READ_SHADOW_DUSK
	return READ_SHADOW_DAY


func _read_char_col(c: Color) -> Color:
	# 밤 최소 밝기 보장: 캐릭터 색 루마가 READ_NIGHT_MIN_LUMA 미만이면 끌어올리고 푸른 달빛 쪽으로 살짝 기울인다
	if phase != Phase.NIGHT:
		return c
	var l := 0.299 * c.r + 0.587 * c.g + 0.114 * c.b
	if l >= READ_NIGHT_MIN_LUMA - 0.001:
		return c
	var add := READ_NIGHT_MIN_LUMA - l
	return Color(clampf(c.r + add * 0.88, 0.0, 1.0), clampf(c.g + add * 1.0, 0.0, 1.0), clampf(c.b + add * 1.18, 0.0, 1.0), c.a)


func _read_pine_fog_col() -> Color:
	if phase == Phase.NIGHT:
		return READ_PINE_FOG_NIGHT
	if phase == Phase.DUSK_WARNING:
		return READ_PINE_FOG_DUSK
	if phase == Phase.DAWN_SUMMARY:
		return READ_PINE_FOG_DAWN
	return READ_PINE_FOG_DAY


func _read_stats_inc(key: String) -> void:
	read_frame_stats[key] = int(read_frame_stats.get(key, 0)) + 1


func _char_tf_begin(cx: float, base_y: float, s: float) -> void:
	_char_tf_ox = cx * (1.0 - s)
	_char_tf_oy = base_y * (1.0 - s)
	_char_tf_s = s
	_char_tf_on = true
	draw_set_transform(Vector2(_char_tf_ox, _char_tf_oy), 0.0, Vector2(s, s))


func _char_tf_end() -> void:
	if _char_tf_on:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		_char_tf_on = false


func _load_char_sheet() -> void:
	# Sprint 34: 뮤즈 캐릭터 시트 v1 아틀라스 + 메타데이터 로드 (실패 시 char_sheet_loaded=false → 코드 드로잉 폴백)
	char_sheet_sprites = {}
	char_sheet_tex = null
	char_sheet_loaded = false
	if not FileAccess.file_exists(CHAR_SHEET_META_PATH):
		return
	var raw := FileAccess.get_file_as_string(CHAR_SHEET_META_PATH)
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return
	var sp: Variant = (parsed as Dictionary).get("sprites", {})
	if not (sp is Dictionary):
		return
	for nm in CHAR_SHEET_NAMES:
		if not (sp as Dictionary).has(nm):
			return
	var atlas_path: String = CHAR_SHEET_DIR + CHAR_SHEET_ATLAS_FILE
	if not ResourceLoader.exists(atlas_path):
		return
	var res: Variant = load(atlas_path)
	if not (res is Texture2D):
		return
	char_sheet_tex = res
	char_sheet_sprites = sp
	char_sheet_loaded = true


func _char_sheet_mod() -> Color:
	# 낮/밤/해질녘 톤 — 밤에도 스프라이트가 묻히지 않게 최소 밝기 유지(RGB 0.86/0.91/1.0)
	if phase == Phase.NIGHT:
		return Color(0.86, 0.91, 1.0)
	if phase == Phase.DUSK_WARNING:
		return Color(1.0, 0.93, 0.88)
	if phase == Phase.DAWN_SUMMARY:
		return Color(1.0, 0.96, 0.93)
	return Color(1.0, 1.0, 1.0)


func _char_sheet_hit_mod(base: Color, src: Dictionary) -> Color:
	# 피격 짧은 화이트 플래시 — hit_flash_until 까지 밝기를 끌어올린다
	var until := float(src.get("hit_flash_until", -1.0))
	if anim_time >= until:
		return base
	var f := clampf((until - anim_time) / 0.12, 0.0, 1.0)
	var k := 1.0 + 1.35 * f
	return Color(base.r * k, base.g * k, base.b * k, base.a)


func _draw_char_sheet(name: String, cx: float, base_y: float, h_local: float, flip: bool = false, mod: Color = Color(1, 1, 1), rot: float = 0.0, off_x: float = 0.0, off_y: float = 0.0, sx_mul: float = 1.0, sy_mul: float = 1.0) -> bool:
	# 캐릭터 시트 아틀라스에서 name 스프라이트를 (cx, base_y)=발밑 기준으로 그린다.
	# _char_tf_begin 배율 좌표계 안에서 동작하며, 끝나면 기존 변환으로 복원한다.
	# flip=true 면 anchor_x 기준 좌우 반전(왼쪽 향함), rot(rad)는 발밑 anchor 기준 회전.
	if not char_sheet_loaded or char_sheet_tex == null:
		return false
	if not char_sheet_sprites.has(name):
		return false
	var sp: Dictionary = char_sheet_sprites[name]
	var rh := float(sp["rh"])
	var rw := float(sp["rw"])
	var k := h_local / maxf(1.0, rh)
	var cs := _char_tf_s if _char_tf_on else 1.0
	var cox := _char_tf_ox if _char_tf_on else 0.0
	var coy := _char_tf_oy if _char_tf_on else 0.0
	var anchor_screen := Vector2(cox + cs * (cx + off_x), coy + cs * (base_y + off_y))
	var sx := cs * k * sx_mul
	if flip:
		sx = -sx
	draw_set_transform(anchor_screen, rot, Vector2(sx, cs * k * sy_mul))
	draw_texture_rect_region(char_sheet_tex, Rect2(-float(sp["ax"]), -float(sp["by"]), rw, rh), Rect2(float(sp["rx"]), float(sp["ry"]), rw, rh), mod)
	if _char_tf_on:
		draw_set_transform(Vector2(_char_tf_ox, _char_tf_oy), 0.0, Vector2(_char_tf_s, _char_tf_s))
	else:
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_read_stats_inc("sheet_" + name)
	_read_stats_inc("sheet_total")
	return true


func _draw_sheet_rim(cx: float, top_y: float, half_w: float, thick: float = 1.0, alpha_mul: float = 1.0) -> void:
	# 스프라이트용 림라이트 — 머리/관 꼭대기 곡선을 따라 짧은 윗호(弧)로 얹어 막대처럼 뜨지 않게 한다
	_read_stats_inc("rim")
	var col := _read_rim_col()
	var ry := half_w * 0.55
	var pts := PackedVector2Array()
	for i in range(7):
		var a := PI + PI * float(i) / 6.0
		pts.append(Vector2(cx + cos(a) * half_w, top_y + ry + sin(a) * ry))
	draw_polyline(pts, Color(col.r, col.g, col.b, col.a * alpha_mul), thick)


func _sheet_dh(name: String, fallback: float) -> float:
	# 캐릭터 시트 메타데이터의 기본 표시 높이(로컬 px) — 아틀라스 재빌드만으로 크기 조율
	if char_sheet_sprites.has(name):
		return float((char_sheet_sprites[name] as Dictionary).get("dh", fallback))
	return fallback


func _sheet_point(name: String, cx: float, base_y: float, h_local: float, flip: bool, rot: float = 0.0, off_x: float = 0.0, off_y: float = 0.0, sx_mul: float = 1.0, sy_mul: float = 1.0, px: float = 0.0, py: float = 0.0) -> Vector2:
	# Sprint 34D: _draw_char_sheet 와 같은 변환(발밑 anchor · 회전 · 좌우 반전 · 비균일 스케일)으로
	# 스프라이트 픽셀(px, py)이 그려지는 좌표를 돌려준다 — 무기 실루엣·눈 발광을 손·눈 픽셀에 붙이기용
	if not char_sheet_sprites.has(name):
		return Vector2(cx + off_x, base_y + off_y)
	var sp: Dictionary = char_sheet_sprites[name]
	var rh := maxf(1.0, float(sp["rh"]))
	var k := h_local / rh
	var lx := (px - float(sp["ax"])) * k * sx_mul
	var ly := (py - float(sp["by"])) * k * sy_mul
	if flip:
		lx = -lx
	return Vector2(cx + off_x, base_y + off_y) + Vector2(lx, ly).rotated(rot)


func _draw_vagrant_hat(cx: float, head_top: float, dh: float) -> void:
	# 방랑자 구분 소품: 챙 넓은 삿갓 (백성 스프라이트에 톤 변주와 함께) — 그림체와 맞게 낮은 채도·음영
	var hw := dh * 0.125
	var hy := head_top + dh * 0.135
	var straw := _read_char_col(Color(0.76, 0.66, 0.42))
	var straw_hi := _read_char_col(Color(0.88, 0.79, 0.55))
	var straw_d := _read_char_col(Color(0.46, 0.38, 0.24))
	# 챙 (어두운 밑선 + 짚색 챙)
	draw_line(Vector2(cx - hw, hy + 0.6), Vector2(cx + hw, hy + 0.6), straw_d, 2.2)
	draw_line(Vector2(cx - hw * 0.86, hy), Vector2(cx + hw * 0.86, hy), straw, 1.6)
	# 원뿔 몸통 + 왼쪽 사면 하이라이트 + 꼭지
	draw_colored_polygon(PackedVector2Array([Vector2(cx - hw * 0.80, hy - 0.4), Vector2(cx, hy - dh * 0.12), Vector2(cx + hw * 0.80, hy - 0.4)]), straw)
	draw_line(Vector2(cx - hw * 0.62, hy - dh * 0.012), Vector2(cx - dh * 0.008, hy - dh * 0.105), straw_hi, 1.1)
	draw_line(Vector2(cx + hw * 0.34, hy - dh * 0.055), Vector2(cx + hw * 0.70, hy - dh * 0.012), straw_d, 1.0)
	draw_rect(Rect2(cx - 1.1, hy - dh * 0.145, 2.2, dh * 0.028), straw_d)


func _draw_unit(u: Dictionary, ui: int) -> void:
	# Sprint 34: 뮤즈 캐릭터 시트 v1 아틀라스 스프라이트로 주민 6역할 렌더링
	#  - 로드 실패 시 기존 코드 드로잉(_draw_unit_code) 폴백
	#  - 쓰러진 무관(눕는 자세)은 기존 코드 드로잉 유지
	if not char_sheet_loaded:
		_draw_unit_code(u, ui)
		return
	var ux := float(u["x"])
	if ux < _view_l_f or ux > _view_r_f:
		return
	var job := int(u["job"])
	if job == Job.OFFICER and bool(u.get("downed", false)):
		_draw_unit_code(u, ui)
		return
	var gy := ground_y
	var t := anim_time + float(ui) * 0.73
	var step := sin(t * 5.5)
	var bob := absf(step) * 1.7
	var atk_left := float(u.get("attack_timer", 0.0))
	var attacking := atk_left > 0.0
	var atk_swing := 0.0
	if attacking:
		atk_swing = sin(t * 11.0)
	# Sprint 34 Fix 유지: 활잡이 대열 깊이 오프셋 — 슬롯별로 발밑을 0~3px 살짝 어긋나게
	if job == Job.ARCHER:
		gy += float(u.get("archer_slot_depth", 0.0))
	var sc := READ_CHAR_SCALE
	var spr := "peasant"
	var dh := 51.0
	var mod := _char_sheet_hit_mod(_char_sheet_mod(), u)
	var flip := false
	var rot := step * 0.018
	var off_x := 0.0
	var off_y := -bob
	var rim_frac := 0.96
	var rim_hw := 4.6
	var sh_frac := 0.81
	var sh_hw := 3.0
	var name_txt := "백성"
	var name_col := Color(1.0, 0.98, 0.90)
	var name_gap := 5.0
	var face := 1.0 if float(u.get("facing", 1.0)) >= 0.0 else -1.0
	var th_env := 0.0
	match job:
		Job.VAGRANT:
			spr = "peasant"
			dh = 51.0
			mod = mod * Color(0.80, 0.74, 0.62)
			rim_frac = 1.0
			rim_hw = 5.4
			sh_frac = 0.78
			sh_hw = 2.8
			name_txt = "방랑자(1)"
			name_col = Color(0.92, 0.92, 0.94)
			name_gap = 12.0
		Job.PEASANT:
			spr = "peasant"
			dh = 51.0
			rim_hw = 2.6
			sh_frac = 0.81
			sh_hw = 2.8
			name_txt = "백성"
		Job.ARCHER:
			spr = "archer"
			dh = 54.0
			rim_frac = 0.965
			rim_hw = 6.6
			sh_frac = 0.765
			sh_hw = 3.0
			name_txt = "활잡이"
			name_col = Color(0.70, 1.0, 0.76)
			var a_side := int(u.get("archer_slot_side", SLOT_UNASSIGNED))
			if a_side != SLOT_UNASSIGNED and a_side < 0:
				flip = true
			if attacking:
				# 활 당기기: 몸을 뒤로 살짝 젖히고 시위를 당긴다
				off_x = -absf(atk_swing) * 2.0
				rot += -0.03 + atk_swing * 0.03
		Job.BUILDER:
			spr = "builder"
			dh = 49.0
			rim_frac = 0.94
			rim_hw = 2.8
			sh_frac = 0.825
			sh_hw = 2.8
			name_txt = "목수"
			name_col = Color(0.70, 0.86, 1.0)
			if attacking:
				# 망치질: 앞뒤로 흔들 + 내려찍기 바운스
				rot += atk_swing * 0.05
				off_y += -absf(atk_swing) * 1.5
		Job.FARMER:
			spr = "farmer"
			dh = 49.0
			rim_frac = 0.962
			rim_hw = 6.2
			sh_frac = 0.83
			sh_hw = 3.0
			name_txt = "농민"
			name_col = Color(1.0, 0.92, 0.56)
			if attacking:
				# 호미질: 앞뒤 흔들
				rot += -atk_swing * 0.05
				off_x = atk_swing * 1.3
		Job.OFFICER:
			spr = "officer"
			dh = 69.0
			rim_frac = 0.812
			rim_hw = 3.8
			sh_frac = 0.615
			sh_hw = 3.4
			name_col = Color(1.0, 0.72, 0.72)
			flip = face < 0.0
			var thrust_sec := float(balance.get_value("officer", "thrust_anim_sec", 0.26))
			var th_left := float(u.get("thrust_timer", 0.0))
			if th_left > 0.0 and thrust_sec > 0.0:
				th_env = sin(clampf(1.0 - th_left / thrust_sec, 0.0, 1.0) * PI)
				# 창 찌르기: face 방향으로 몸이 쭉 뻗는다
				off_x = face * th_env * 10.0
				rot += face * th_env * 0.14
			if float(u.get("max_hp", 0.0)) > 0.0:
				name_txt = "무관 %d/%d" % [int(ceil(float(u.get("hp", 0.0)))), int(float(u.get("max_hp", 0.0)))]
			else:
				name_txt = "무관"
	dh = _sheet_dh(spr, dh)
	# 접지 그림자 (가독성 패스 유지)
	_draw_char_shadow(ux, maxf(9.0, dh * 0.19) * sc, gy, 3.2)
	_char_tf_begin(ux, gy, sc)
	var ok_sheet := _draw_char_sheet(spr, ux, gy, dh, flip, mod, rot, off_x, off_y)
	if ok_sheet:
		# 머리 위 림라이트·어깨 림 (기존 유지 — 스프라이트 머리 꼭대기에 맞춘 위치)
		_draw_sheet_rim(ux + off_x, gy + off_y - dh * rim_frac, rim_hw, 1.0, 0.95)
		_draw_sheet_rim(ux + off_x, gy + off_y - dh * sh_frac, sh_hw, 1.0, 0.70)
		if job == Job.VAGRANT:
			_draw_vagrant_hat(ux + off_x, gy + off_y - dh, dh)
		if job == Job.OFFICER and th_env > 0.05:
			# 창 찌르기 잔상 (밝은 수평 궤적)
			var tipx := ux + face * (dh * 0.28 + 6.0 + th_env * 14.0)
			var ly := gy - dh * 0.56
			draw_line(Vector2(tipx, ly), Vector2(tipx + face * (10.0 + th_env * 20.0), ly), Color(1.0, 0.96, 0.86, 0.80 * th_env), 2.4)
			draw_line(Vector2(tipx, ly - 3.0), Vector2(tipx + face * (7.0 + th_env * 12.0), ly - 3.0), Color(0.92, 0.94, 0.98, 0.60 * th_env), 1.4)
	_draw_scaled_nameplate(ux, gy, gy - dh - name_gap, name_txt, name_col)
	# Sprint 18: 들고 있는 수입 엽전 (세자 앞에서 뱉는다)
	var carry18 := int(u.get("carry_coins", 0))
	if carry18 > 0:
		for ci in range(mini(carry18, 6)):
			_draw_yeopjeon(Vector2(ux + 13.0 + float(ci % 2) * 8.0, gy - 56.0 - float(ci / 2) * 7.0), 4.5)
		_draw_scaled_nameplate(ux, gy, gy - 80.0, "엽전 %d" % carry18, Color(1.0, 0.90, 0.52))
	_char_tf_end()


func get_dokkaebi_weapon_kind(variant: String) -> String:
	# Sprint 34D: 기존 코드 드로잉(_draw_dokkaebi_code)의 무기 분기를 그대로 따른다
	#  - swift(잡귀) = 쌍단도 · brute(거대) = 큰 몽둥이 · normal/weak/꽝 = 몽둥이 · thief/flyer = 무기 없음
	if variant == "thief" or variant == "flyer":
		return ""
	if variant == "swift":
		return "daggers"
	return "club"


func _draw_dokkaebi_eye_glow(ex: float, anchor_y: float, dh: float, flip: bool, rot: float, off_x: float, off_y: float, sxm: float, sym: float, t: float) -> void:
	# Sprint 34D: 약한 보라 눈 발광 복원 — 원화의 두 눈 픽셀을 잇는 짧은 보라 글로우 1줄(과하지 않게, 은은한 맥동)
	#  (원화 눈 자체가 밝은 보라라 중심점은 얹지 않고 발광만 1개 드로우콜로 — 야간 다수 도깨비 드로우 비용 절약)
	if not char_sheet_sprites.has("dokkaebi"):
		return
	var pulse := 0.5 + 0.5 * sin(t * 3.2)
	var p0 := _sheet_point("dokkaebi", ex, anchor_y, dh, flip, rot, off_x, off_y, sxm, sym, float(DOKKAEBI_SHEET_EYES[0].x), float(DOKKAEBI_SHEET_EYES[0].y))
	var p1 := _sheet_point("dokkaebi", ex, anchor_y, dh, flip, rot, off_x, off_y, sxm, sym, float(DOKKAEBI_SHEET_EYES[1].x), float(DOKKAEBI_SHEET_EYES[1].y))
	draw_line(p0, p1, Color(0.74, 0.46, 1.0, 0.30 + 0.08 * pulse), maxf(3.2, dh * 0.098))
	_read_stats_inc("dokkaebi_eye_glow")


func _draw_dokkaebi_weapon_overlay(variant: String, ex: float, gy: float, dh: float, flip: bool, rot: float, oy: float, sxm: float, sym: float) -> void:
	# Sprint 34D: 위협 구분용 무기 실루엣 복원 — 시트 스프라이트는 유지하고 손 픽셀에 붙여 그린다
	#  - 같은 화풍의 어두운 먹빛/남보라 톤(과한 원색·검은 박스 금지), 변형 분기는 _draw_dokkaebi_code 그대로
	var kind := get_dokkaebi_weapon_kind(variant)
	if kind == "":
		return
	var facing := -1.0 if flip else 1.0
	var ink := Color(0.20, 0.17, 0.31, 0.97)
	var ink_hi := Color(0.46, 0.40, 0.64, 0.88)
	var stud := Color(0.62, 0.57, 0.82, 0.92)
	if kind == "daggers":
		# 쌍단도(잡귀): 양손에서 바깥쪽으로 뻗은 짧은 칼날 두 자루
		var steel := Color(0.72, 0.68, 0.88, 0.95)
		for side_i in range(2):
			var hpx: Vector2 = DOKKAEBI_SHEET_HAND_FRONT if side_i == 0 else DOKKAEBI_SHEET_HAND_BACK
			var hp := _sheet_point("dokkaebi", ex, gy, dh, flip, rot, 0.0, oy, sxm, sym, hpx.x, hpx.y)
			var out_dir := facing if side_i == 0 else -facing
			var tip := hp + Vector2(out_dir * dh * 0.36, -dh * 0.05)
			var dir := (tip - hp).normalized()
			var nrm := Vector2(-dir.y, dir.x)
			# 칼날 = 가는 강철빛 선(기존 코드 드로잉의 짧은 사각 칼날과 같은 실루엣) + 밝은 등선 — 폴리곤 삼각분할 없이 드로우 비용 절약
			draw_line(hp, tip, steel, maxf(2.0, dh * 0.060))
			draw_line(hp.lerp(tip, 0.12) + nrm * dh * 0.016, tip - dir * dh * 0.02 + nrm * dh * 0.004, Color(0.92, 0.90, 1.0, 0.85), maxf(0.9, dh * 0.018))
		_read_stats_inc("dokkaebi_daggers")
		return
	# 몽둥이(일반·약한·거대·꽝): 앞손에서 위로 쥔 어두운 몽둥이 — 거대는 더 길고 굵게
	var big := variant == "brute"
	var hand := _sheet_point("dokkaebi", ex, gy, dh, flip, rot, 0.0, oy, sxm, sym, DOKKAEBI_SHEET_HAND_FRONT.x, DOKKAEBI_SHEET_HAND_FRONT.y)
	var club_len := dh * (0.64 if big else 0.56)
	var head_r := maxf(2.6, dh * (0.125 if big else 0.095))
	var butt := hand + Vector2(facing * dh * 0.03, club_len * 0.27)
	var top := hand + Vector2(facing * dh * 0.10, -club_len * 0.73)
	# 몽둥이 = 머리 사각 + 손잡이 사각(픽셀아트 블록 · 폴리곤 삼각분할 없이 드로우 비용 절약)
	var head_h := maxf(4.0, club_len * 0.42)
	var head_bot_y := top.y + head_h
	draw_rect(Rect2(top.x - head_r, top.y, head_r * 2.0, head_h), ink)
	var grip_x := lerpf(butt.x, top.x, 0.45)
	var handle_top := head_bot_y - 1.0
	var handle_w := maxf(2.2, head_r * 0.64)
	draw_rect(Rect2(grip_x - handle_w * 0.5, handle_top, handle_w, maxf(1.0, butt.y - handle_top)), ink)
	# 바깥쪽 등선 하이라이트 1줄 + 머리 못 2개(은보라 회색, 원색 아님)
	draw_line(Vector2(top.x + head_r, top.y + 1.0), Vector2(top.x + head_r, head_bot_y - 1.0), ink_hi, maxf(1.0, dh * 0.026))
	var st_sz := maxf(1.4, dh * 0.044)
	draw_rect(Rect2(top.x - head_r * 0.30, top.y + head_h * 0.30, st_sz, st_sz), stud)
	draw_rect(Rect2(top.x + head_r * 0.18, top.y + head_h * 0.56, st_sz, st_sz), stud)
	_read_stats_inc("dokkaebi_club")


func _draw_dokkaebi(e: Dictionary) -> void:
	# Sprint 34: 뮤즈 캐릭터 시트 v1 '도깨비' 스프라이트 1종을 변형별 크기·색조(modulate)·날개/효과로 구분
	#  - 로드 실패 시 기존 코드 드로잉(_draw_dokkaebi_code) 폴백
	if not char_sheet_loaded:
		_draw_dokkaebi_code(e)
		return
	var ex := float(e["x"])
	if ex < _view_l_f or ex > _view_r_f:
		return
	var gy := ground_y
	var variant := str(e.get("variant", "normal"))
	var t := anim_time + ex * 0.013
	var bribed := bool(e.get("bribed", false))
	var stagger := float(e.get("stagger_timer", 0.0))
	var windup := float(e.get("thief_windup", 0.0))
	var dash_state := str(e.get("dash_state", ""))
	var dash_dir := float(e.get("dash_dir", 1.0))
	var side := int(e.get("side", -1))
	var flip := side > 0
	if absf(dash_dir) > 0.01:
		flip = dash_dir < 0.0
	var facing := -1.0 if flip else 1.0
	if bool(e.get("carrying_seal", false)):
		# Sprint 22 유지: 어보를 들고 도망가는 도깨비 — 금빛 오라 · 남은 시간 바 · 머리 위 카운트다운
		var cfx := float(e["x"])
		var gate_x := float(e.get("seal_escape_gate_x", cfx))
		var spd_c := maxf(1.0, float(e.get("seal_escape_speed", 1.0)))
		var tot_c := maxf(1.0, float(e.get("seal_escape_total_dist", absf(gate_x - cfx))))
		var prog_c := clampf(1.0 - absf(gate_x - cfx) / tot_c, 0.0, 1.0)
		draw_circle(Vector2(cfx, gy - 34.0), 38.0, Color(1.0, 0.78, 0.24, 0.14 + 0.06 * sin(t * 9.0)))
		draw_arc(Vector2(cfx, gy - 34.0), 30.0, 0.0, TAU, 20, Color(1.0, 0.86, 0.36, 0.55), 2.0)
		draw_rect(Rect2(cfx - 30.0, gy - 132.0, 60.0, 7.0), Color(0.08, 0.07, 0.06, 0.82))
		draw_rect(Rect2(cfx - 30.0, gy - 132.0, 60.0 * prog_c, 7.0), Color(1.0, 0.42, 0.30))
		_draw_nameplate(cfx, gy - 138.0, "어보! 귀문까지 %.1fs" % (absf(gate_x - cfx) / spd_c), Color(1.0, 0.86, 0.36))
	if variant == "flyer":
		# 날도깨비: 같은 도깨비 스프라이트를 공중에 띄우고 박쥐 날개(코드)를 뒤에 단다
		var hover := gy - 50.0 + sin(t * 5.5) * 7.0
		var wing_flap := sin(t * 16.0) * 10.0
		var f_mod := _char_sheet_hit_mod(_char_sheet_mod(), e) * Color(0.92, 0.74, 0.98)
		_draw_char_shadow(ex, 12.0 * READ_DOKKAEBI_SCALE, gy, 3.0)
		_char_tf_begin(ex, gy, READ_DOKKAEBI_SCALE)
		# 날개 (2겹, 반투명)
		draw_colored_polygon(PackedVector2Array([Vector2(ex - 8.0, hover - 24.0), Vector2(ex - 34.0, hover - 40.0 - wing_flap), Vector2(ex - 26.0, hover - 18.0), Vector2(ex - 10.0, hover - 14.0)]), Color(0.56, 0.14, 0.44, 0.88))
		draw_colored_polygon(PackedVector2Array([Vector2(ex + 8.0, hover - 24.0), Vector2(ex + 34.0, hover - 40.0 - wing_flap), Vector2(ex + 26.0, hover - 18.0), Vector2(ex + 10.0, hover - 14.0)]), Color(0.56, 0.14, 0.44, 0.88))
		draw_colored_polygon(PackedVector2Array([Vector2(ex - 8.0, hover - 22.0), Vector2(ex - 22.0, hover - 12.0), Vector2(ex - 8.0, hover - 10.0)]), Color(0.72, 0.18, 0.50, 0.65))
		draw_colored_polygon(PackedVector2Array([Vector2(ex + 8.0, hover - 22.0), Vector2(ex + 22.0, hover - 12.0), Vector2(ex + 8.0, hover - 10.0)]), Color(0.72, 0.18, 0.50, 0.65))
		draw_circle(Vector2(ex, hover - 6.0), 18.0, Color(0.94, 0.22, 0.56, 0.10))
		var f_dh := _sheet_dh("dokkaebi", 46.0) * 0.92
		var f_ok := _draw_char_sheet("dokkaebi", ex, hover + 20.0, f_dh, flip, f_mod, sin(t * 5.5) * 0.06, 0.0, 0.0)
		if f_ok:
			_draw_sheet_rim(ex, hover - 23.4, 2.8, 1.0, 0.95)
			_draw_sheet_rim(ex, hover - 6.0, 3.0, 1.0, 0.70)
		# Sprint 34D: 약한 보라 눈 발광 (날도깨비도 같은 원화 얼굴)
		_draw_dokkaebi_eye_glow(ex, hover + 20.0, f_dh, flip, sin(t * 5.5) * 0.06, 0.0, 0.0, 1.0, 1.0, t)
		var lbl_f := "날도깨비"
		if bribed:
			draw_circle(Vector2(ex, hover - 26.0), 6.0, Color(1.0, 0.86, 0.30))
			draw_rect(Rect2(ex - 2.0, hover - 28.0, 4.0, 4.0), Color(0.4, 0.3, 0.1))
		_draw_scaled_nameplate(ex, gy, hover - 30.0, lbl_f, Color(1.0, 0.56, 0.84))
		_char_tf_end()
		return
	# -------- 지상 도깨비 변형: 크기·색조·연출로 구분 --------
	var base_dh := _sheet_dh("dokkaebi", 46.0)
	var dh := base_dh
	var mod := _char_sheet_hit_mod(_char_sheet_mod(), e)
	var label := str(e.get("label", "도깨비"))
	var speed_anim := 6.0
	if variant == "swift":
		dh = base_dh * 0.74
		label = "잡귀"
		speed_anim = 10.0
		mod = mod * Color(0.80, 0.72, 1.0)
	elif variant == "brute":
		dh = base_dh * 1.57
		label = "거대 도깨비"
		speed_anim = 4.5
		mod = mod * Color(1.0, 0.72, 0.66)
	elif variant == "weak":
		dh = base_dh * 0.83
		speed_anim = 8.0
		mod = mod * Color(0.86, 0.86, 0.94)
	elif variant == "thief":
		# 어보도둑: 어두운 먹빛 도깨비 + 금빛 복면 + 어보 자루
		dh = base_dh * 0.98
		mod = mod * Color(0.36, 0.32, 0.44)
	elif bool(e.get("from_peddler", false)):
		label = "도깨비(꽝)"
	if bribed:
		mod = mod.lerp(Color(0.98, 0.80, 0.34), 0.45)
	var w := dh * 0.55
	var h := dh
	# Sprint 18 유지: 돌진 예비 동작(붉은 링 + 느낌표 텔레그래프) / 돌진 잔상
	if dash_state == "windup":
		var wp := 1.0 - clampf(float(e.get("dash_timer", 0.0)) / 0.5, 0.0, 1.0)
		draw_circle(Vector2(ex, gy - h * 0.5), w * 1.5 + wp * 12.0, Color(1.0, 0.30, 0.16, 0.14 + 0.10 * wp))
		draw_arc(Vector2(ex, gy - h * 0.5), w * 1.15 + wp * 14.0, -PI * 0.5, -PI * 0.5 + TAU * wp, 20, Color(1.0, 0.42, 0.20, 0.95), 3.0)
		draw_rect(Rect2(ex - 3.0, gy - h - 40.0, 6.0, 16.0), Color(1.0, 0.36, 0.22))
		draw_rect(Rect2(ex - 3.0, gy - h - 20.0, 6.0, 5.0), Color(1.0, 0.36, 0.22))
	# 위험 발광 (어둠 속에서 붉은 기운)
	if phase == Phase.NIGHT:
		draw_circle(Vector2(ex, gy - h * 0.5), w * 1.25, Color(0.92, 0.20, 0.24, 0.07 + 0.02 * sin(t * 5.0)))
	# Sprint 33 가독성: 접지 그림자 + 표시 배율(118%)
	_draw_char_shadow(ex, w * 0.56 * READ_DOKKAEBI_SCALE, gy, 3.2)
	_char_tf_begin(ex, gy, READ_DOKKAEBI_SCALE)
	if dash_state == "dash":
		# 돌진 잔상: 같은 스프라이트를 뒤쪽에 옅게 여러 겹 (돌진 방향으로 앞으로 기울임)
		for di in range(3, 0, -1):
			var aix := ex - dash_dir * float(di) * 13.0
			_draw_char_sheet("dokkaebi", aix, gy, dh, flip, Color(mod.r, mod.g, mod.b, 0.26 - float(di) * 0.06), 0.20 * facing, 0.0, 0.0, 1.10, 0.94)
	var stride := sin(t * speed_anim) * (1.0 if variant != "brute" else 0.5)
	var oy := -absf(stride) * 0.7
	var lean := sin(t * speed_anim * 0.5) * 0.02
	var sxm := 1.0
	var sym := 1.0
	if dash_state == "dash":
		lean = 0.24 * facing
		sxm = 1.12
		sym = 0.94
	elif stagger > 0.0:
		lean = sin(t * 9.0) * 0.09
	elif variant == "brute":
		oy += sin(t * 3.0) * 1.4
	var d_ok := _draw_char_sheet("dokkaebi", ex, gy, dh, flip, mod, lean, 0.0, oy, sxm, sym)
	if d_ok:
		# Sprint 33 가독성: 이마 위 림라이트 (낮 따뜻한 빛 / 밤 달빛 청백)
		_draw_sheet_rim(ex, gy + oy - dh * 0.985, maxf(2.6, dh * 0.06), 1.0, 0.95)
		_draw_sheet_rim(ex, gy + oy - dh * 0.72, maxf(3.0, dh * 0.065), 1.0, 0.70)
		# Sprint 34D: 약한 보라 눈 발광 + 위협 구분용 무기 실루엣(몽둥이·쌍단도)
		_draw_dokkaebi_eye_glow(ex, gy, dh, flip, lean, 0.0, oy, sxm, sym, t)
		_draw_dokkaebi_weapon_overlay(variant, ex, gy, dh, flip, lean, oy, sxm, sym)
	if variant == "thief":
		# 금빛 복면 띠 + 등 뒤 어보 자루 + 0.9초 금빛 경고
		draw_rect(Rect2(ex - facing * 2.0 - 6.0, gy + oy - dh * 0.855, 12.0, 2.4), Color(0.94, 0.80, 0.32))
		draw_circle(Vector2(ex - facing * 9.0, gy + oy - dh * 0.55), 7.0, Color(0.56, 0.40, 0.22))
		draw_rect(Rect2(ex - facing * 9.0 - 3.0, gy + oy - dh * 0.64, 6.0, 7.0), Color(1.0, 0.90, 0.32))
		draw_circle(Vector2(ex, gy + oy - dh * 0.62), 22.0, Color(1.0, 0.72, 0.20, 0.08 + 0.04 * sin(t * 8.0)))
		if windup > 0.0:
			var frac := clampf(windup / maxf(0.05, float(e.get("steal_windup_sec", 0.9))), 0.0, 1.0)
			draw_arc(Vector2(ex, gy + oy - dh * 0.70), 26.0, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - frac), 20, Color(1.0, 0.86, 0.30, 0.95), 3.5)
			draw_rect(Rect2(ex - 3.0, gy - dh - 30.0, 6.0, 16.0), Color(1.0, 0.80, 0.20))
			draw_rect(Rect2(ex - 3.0, gy - dh - 11.0, 6.0, 5.0), Color(1.0, 0.80, 0.20))
			draw_circle(Vector2(ex, gy + oy - dh * 0.70), 14.0, Color(1.0, 0.86, 0.30, 0.18 + 0.12 * sin(t * 18.0)))
	# 상태 표시: 경직(별 회전), 뇌물(엽전 + 멍), 체력 바
	if stagger > 0.0:
		for k in range(3):
			var ang := t * 6.0 + float(k) * TAU / 3.0
			draw_circle(Vector2(ex + cos(ang) * 14.0, gy - dh - 10.0 + sin(ang) * 4.0), 2.5, Color(1.0, 0.90, 0.40))
	if bribed:
		draw_circle(Vector2(ex, gy - dh - 14.0), 7.0, Color(1.0, 0.86, 0.30))
		draw_rect(Rect2(ex - 2.0, gy - dh - 16.0, 4.0, 4.0), Color(0.42, 0.30, 0.10))
		_draw_scaled_nameplate(ex, gy, gy - dh - 26.0, "뇌물", Color(1.0, 0.90, 0.52))
		_char_tf_end()
		return
	if variant == "brute" or float(e.get("hp", 1.0)) < float(e.get("max_hp", 1.0)) - 0.01:
		var hr := clampf(float(e["hp"]) / maxf(1.0, float(e["max_hp"])), 0.0, 1.0)
		draw_rect(Rect2(ex - w * 0.5, gy - dh - 9.0, w, 3.0), Color(0.14, 0.05, 0.06))
		draw_rect(Rect2(ex - w * 0.5, gy - dh - 9.0, w * hr, 3.0), Color(0.94, 0.34, 0.30))
	_draw_scaled_nameplate(ex, gy, gy - dh - 13.0, label, Color(0.86, 0.72, 1.0) if variant == "swift" else Color(1.0, 0.58, 0.58))
	_char_tf_end()


func get_prince_mount_layout(gy: float, bob: float) -> Dictionary:
	# Sprint 34D: 세자 기마 배치 — 발밑 기준선/안장 윗선/이름표·기력 바·속도 핍·지침 라벨 y (위로 쌓아 겹침 없음)
	var rider_h := _sheet_dh("prince", 62.0)
	var saddle_top := gy - PRINCE_SADDLE_TOP_OFFSET - bob * 0.2
	var rider_gy := gy - PRINCE_RIDER_BASE_OFFSET - bob * 0.2
	var name_y := rider_gy - rider_h - 6.0
	return {
		"rider_h": rider_h,
		"saddle_top": saddle_top,
		"rider_gy": rider_gy,
		"seat_gap": rider_gy - saddle_top,
		"name_y": name_y,
		"name_box_top": name_y - 16.0,
		"bar_y": name_y - 22.0,
		"pip_y": name_y - 28.0,
		"pant_y": name_y - 40.0,
		"rider_mid_y": rider_gy - rider_h * 0.52,
		"seal_y": rider_gy - rider_h * 0.66,
		"sweat_y": rider_gy - rider_h * 0.80,
	}


func _draw_crown_prince_and_mount() -> void:
	# Sprint 34: 뮤즈 캐릭터 시트 v1 '세자' 스프라이트를 기존 탈것 위에 올려 기마 자세로 그린다
	#  - 로드 실패 시 기존 코드 드로잉(_draw_crown_prince_and_mount_code) 폴백
	#  - Sprint 34D: 발밑 기준선을 안장 윗선까지 올려(gy-9 → gy-28) 도포 자락이 말 몸통·다리·안장을 덮지 않게 조정
	if not char_sheet_loaded:
		_draw_crown_prince_and_mount_code()
		return
	var kx := king_x
	var gy := ground_y
	var facing := 1.0 if king_facing >= 0.0 else -1.0
	var moving := king_moving
	var gallop := sin(ride_cycle)
	var bob := (absf(gallop) * 2.2) if moving else sin(anim_time * 2.2) * 0.8
	var lay := get_prince_mount_layout(gy, bob)
	var rider_h := float(lay["rider_h"])
	var rider_gy := float(lay["rider_gy"])
	var saddle_top := float(lay["saddle_top"])
	var rider_mid := float(lay["rider_mid_y"])
	var name_y := float(lay["name_y"])
	var bar_y := float(lay["bar_y"])
	var pip_y := float(lay["pip_y"])
	var pant_y := float(lay["pant_y"])
	var seal_y := float(lay["seal_y"])
	var sweat_y := float(lay["sweat_y"])
	var body_y := gy - PRINCE_SADDLE_TOP_OFFSET - bob
	# Sprint 33 가독성: 접지 그림자 + 표시 배율 115% (세자·탈것 함께)
	_draw_char_shadow(kx, 34.0 * READ_PRINCE_SCALE, gy, 4.0)
	_char_tf_begin(kx, gy, READ_PRINCE_SCALE)
	_draw_mount_sprite(current_mount, kx, gy, facing, moving, ride_cycle)
	# Sprint 34D: 안장 접촉선 — 안장 윗선에 세자가 앉는 자리의 어두운 접촉 그림자(떠 보이지 않게 말 위에 붙인다)
	_read_stats_inc("prince_seat_line")
	draw_rect(Rect2(kx - 12.0, saddle_top - 0.4, 24.0, 2.0), Color(0.12, 0.07, 0.09, 0.55))
	# ---------------- 세자 (기마 자세) — 시트 스프라이트 ----------------
	var rider_dx := facing * (1.4 if moving else 0.0)
	var p_mod := _char_sheet_mod()
	if hit_flash_timer > 0.0:
		var hf := clampf(hit_flash_timer * 5.0, 0.0, 1.0)
		p_mod = Color(p_mod.r * (1.0 + 1.1 * hf), p_mod.g * (1.0 + 1.1 * hf), p_mod.b * (1.0 + 1.1 * hf), 1.0)
	var p_rot := facing * (sin(ride_cycle * 0.5) * 0.02 if moving else sin(anim_time * 2.2) * 0.006)
	var p_ok := _draw_char_sheet("prince", kx, rider_gy, rider_h, facing < 0.0, p_mod, p_rot, rider_dx, 0.0)
	if p_ok:
		_draw_sheet_rim(kx + rider_dx, rider_gy - rider_h * 0.99, 3.4, 1.0, 0.95)
		_draw_sheet_rim(kx + rider_dx, rider_gy - rider_h * 0.66, 3.2, 1.0, 0.70)
	# Sprint 24 유지: 손에 든 횃불 (밤이면 불꽃·빛, 낮에는 꺼진 자루) — Sprint 34D: 올라간 세자 손 높이 보정
	_draw_prince_torch(Vector2(0.0, PRINCE_TORCH_RIDER_OFFSET_Y))
	# 보호 부적 오라
	if has_protection_talisman:
		draw_circle(Vector2(kx, rider_mid), 42.0, Color(0.45, 0.95, 0.80, 0.14 + 0.03 * sin(anim_time * 4.0)))
		draw_arc(Vector2(kx, rider_mid), 34.0, 0.0, TAU, 24, Color(0.60, 1.0, 0.86, 0.22), 1.5)
	# 어보 (등 뒤 금빛 괘)
	if has_royal_seal:
		draw_rect(Rect2(kx - facing * 14.0 - 4.0, seal_y, 8.0, 10.0), Color(1.0, 0.92, 0.32))
		draw_rect(Rect2(kx - facing * 14.0 - 2.0, seal_y + 3.0, 4.0, 4.0), Color(0.86, 0.30, 0.24))
	else:
		draw_circle(Vector2(kx, rider_mid), 30.0, Color(0.20, 0.10, 0.10, 0.18))
	_draw_scaled_nameplate(kx, gy, name_y, "주머니 가득" if is_pouch_full() else "세자", Color(1.0, 0.46, 0.42) if is_pouch_full() else Color(0.78, 0.90, 1.0))
	# 탈것 기력 바 (회복 지점에서 반짝)
	var st_ratio := clampf(mount_stamina / maxf(1.0, mount_max_stamina), 0.0, 1.0)
	draw_rect(Rect2(kx - 22.0, bar_y, 44.0, 5.0), Color(0.08, 0.08, 0.10, 0.78))
	draw_rect(Rect2(kx - 22.0, bar_y, 44.0 * st_ratio, 5.0), Color(0.52, 0.92, 0.86) if _get_near_stamina_spot() != -1 else Color(0.58, 0.74, 0.94))
	if _get_near_stamina_spot() != -1 and mount_stamina < mount_max_stamina:
		draw_circle(Vector2(kx, rider_mid), 36.0, Color(0.56, 1.0, 0.72, 0.10 + 0.04 * sin(anim_time * 8.0)))
	# 엽전 더미
	var stack_n := mini(6, int(ceil(float(king_coins) / 3.0)))
	for si in range(stack_n):
		_draw_yeopjeon(Vector2(kx - 26.0, body_y - 14.0 - float(si) * 6.0), 4.5)
	# Sprint 18: 속도 3단계 표시 (걷기·달리기·전력질주 핍 3칸) + 전력질주 속도선
	var tier_now := speed_tier if moving else 0
	var tier_cols: Array = [Color(0.64, 0.76, 0.86), Color(0.52, 0.88, 0.98), Color(1.0, 0.72, 0.30)]
	for ti in range(3):
		var pip_x := kx - 10.0 + float(ti) * 10.0
		if moving and ti <= tier_now:
			draw_circle(Vector2(pip_x, pip_y), 3.6, tier_cols[ti])
		else:
			draw_arc(Vector2(pip_x, pip_y), 3.2, 0.0, TAU, 10, Color(0.60, 0.66, 0.74, 0.55), 1.2)
	if moving and tier_now == 2:
		for si in range(4):
			var ly := gy - 26.0 - float(si) * 9.0
			var lx := kx - facing * (46.0 + float(si % 2) * 10.0 + sin(anim_time * 18.0 + float(si)) * 4.0)
			draw_line(Vector2(lx, ly), Vector2(lx - facing * 26.0, ly), Color(0.92, 0.96, 1.0, 0.55), 2.0)
	# Sprint 18: 지침(헥헥) — 땀방울 + '헉… 헉…' 말풍선
	if stamina_tired:
		var pant := sin(anim_time * 9.0) * 2.0
		_draw_scaled_nameplate(kx, gy, pant_y, "헉… 헉…", Color(1.0, 0.62, 0.42))
		for di in range(3):
			var dlx := kx + facing * (18.0 + float(di) * 7.0) + sin(anim_time * 7.0 + float(di)) * 3.0
			var dly := sweat_y - float(di) * 7.0 - fmod(anim_time * 30.0 + float(di) * 9.0, 14.0) + pant
			draw_circle(Vector2(dlx, dly), 2.4, Color(0.62, 0.86, 1.0, 0.85))
	# Sprint 18: 터치 드래그 임계 표시 — 누른 지점 기준 70px(걷기) / 190px(달리기) 눈금과 현재 끌기 위치
	_char_tf_end()
	if pointer_held:
		var vw18 := get_viewport_rect().size.x if get_viewport() != null else 1280.0
		var cam_wx: float = cam.position.x if cam != null else king_x
		var origin_wx := cam_wx + (pointer_press_origin.x - vw18 * 0.5)
		var cur_wx := cam_wx + (pointer_screen_pos.x - vw18 * 0.5)
		var gy_line := gy - 5.0
		for thr_pair in [[70.0, Color(0.62, 0.86, 1.0, 0.40)], [190.0, Color(1.0, 0.74, 0.34, 0.40)]]:
			var thr_d := float(thr_pair[0])
			var thr_c: Color = thr_pair[1]
			draw_line(Vector2(origin_wx, gy_line), Vector2(origin_wx + thr_d, gy_line), thr_c, 2.5)
			draw_line(Vector2(origin_wx, gy_line), Vector2(origin_wx - thr_d, gy_line), thr_c, 2.5)
			draw_line(Vector2(origin_wx + thr_d, gy_line - 6.0), Vector2(origin_wx + thr_d, gy_line + 6.0), thr_c, 2.5)
			draw_line(Vector2(origin_wx - thr_d, gy_line - 6.0), Vector2(origin_wx - thr_d, gy_line + 6.0), thr_c, 2.5)
		draw_circle(Vector2(origin_wx, gy_line), 5.0, Color(1.0, 1.0, 1.0, 0.55))
		draw_line(Vector2(origin_wx, gy_line), Vector2(cur_wx, gy_line), Color(1.0, 0.92, 0.5, 0.85), 3.0)
		_draw_nameplate(cur_wx, gy_line - 18.0, ["걷기", "달리기", "전력질주"][clampi(int(speed_tier), 0, 2)], Color(1.0, 0.94, 0.66))
	_char_tf_end()


func _draw_general_sheet() -> void:
	# Sprint 34: 뮤즈 캐릭터 시트 v1 '장군' 스프라이트(용 깃발 포함) — 로드 실패 시 _draw_general_code 폴백
	if not char_sheet_loaded:
		_draw_general_code(float(general["x"]))
		return
	var gx := float(general["x"])
	var gy := ground_y
	var g_state := int(general.get("state", GeneralState.FOLLOW_KING))
	var g_facing := 1.0
	if g_state == GeneralState.IMPULSE_CHASE:
		g_facing = signf(float(general.get("chase_dir", 1.0)))
	elif g_state == GeneralState.FOLLOW_KING:
		g_facing = 1.0 if king_facing >= 0.0 else -1.0
	elif g_state == GeneralState.DEFEND_WEAK_WALL:
		g_facing = signf(float(general.get("x", 0.0))) if absf(float(general.get("x", 0.0))) > 1.0 else 1.0
	var flip := g_facing < 0.0
	var t := anim_time + gx * 0.011
	var step := sin(t * 6.0)
	var bob := absf(step) * 1.8
	var dh := _sheet_dh("general", 86.0)
	var mod := _char_sheet_hit_mod(_char_sheet_mod(), general)
	_draw_char_shadow(gx, 13.0 * READ_GENERAL_SCALE, gy, 3.4)
	_char_tf_begin(gx, gy, READ_GENERAL_SCALE)
	var g_ok := _draw_char_sheet("general", gx, gy, dh, flip, mod, step * 0.014 * g_facing, 0.0, -bob)
	if g_ok:
		_draw_sheet_rim(gx, gy - bob - dh * 0.748, 4.4, 1.0, 0.95)
		_draw_sheet_rim(gx, gy - bob - dh * 0.585, 4.0, 1.0, 0.70)
	_draw_scaled_nameplate(gx, gy, gy - dh - 8.0, str(general["name"]), Color(0.60, 0.96, 1.0))
	_char_tf_end()


func _draw_scaled_nameplate(cx: float, base_y: float, y_local: float, label: String, col: Color = Color(1, 1, 1)) -> void:
	# 캐릭터 배율 변환 중에도 이름표는 글자 크기를 유지하고 머리 위로만 올린다
	var s := _char_tf_s
	_char_tf_end()
	_draw_nameplate(cx, base_y - (base_y - y_local) * s, label, col)
	_char_tf_begin(cx, base_y, s)


func _draw_char_shadow(cx: float, half_w: float, gy: float, h: float = 3.2) -> void:
	_read_stats_inc("shadow")
	var sc := _read_shadow_col()
	draw_rect(Rect2(cx - half_w, gy - 2.4, half_w * 2.0, h), sc)
	draw_rect(Rect2(cx - half_w * 0.62, gy - 0.8, half_w * 1.24, h * 0.75), Color(sc.r, sc.g, sc.b, sc.a * 0.78))


func _draw_char_rim(cx: float, top_y: float, half_w: float) -> void:
	_read_stats_inc("rim")
	draw_rect(Rect2(cx - half_w, top_y - 0.6, half_w * 2.0, 1.8), _read_rim_col())


func _draw_char_shoulder_rim(cx: float, y_top: float, half_w: float, w: float = 4.0) -> void:
	_read_stats_inc("rim")
	draw_rect(Rect2(cx + half_w - w, y_top - 0.8, w, 1.6), _read_rim_col())


func get_interact_pulse_strength(world_x: float) -> float:
	# 가까이 갔을 때만 펄스를 보여주기 위한 근접 계수 (0 = 범위 밖, 1 = 바로 곁)
	return clampf(1.0 - absf(king_x - world_x) / READ_INTERACT_PULSE_RADIUS, 0.0, 1.0)


func _draw_interact_pulse(x: float, y_feet: float, radius: float, col: Color) -> bool:
	# 가까이 갔을 때만 가볍게 퍼지는 펄스 링 (상시 마커 대신)
	var k := get_interact_pulse_strength(x)
	if k <= 0.001:
		return false
	var t := fmod(anim_time * 1.15, 1.0)
	_read_stats_inc("pulse")
	draw_arc(Vector2(x, y_feet), radius + t * 12.0, 0.0, TAU, 20, Color(col.r, col.g, col.b, 0.62 * k * (1.0 - t)), 2.0)
	var t2 := fmod(t + 0.5, 1.0)
	draw_arc(Vector2(x, y_feet), radius + t2 * 12.0, 0.0, TAU, 20, Color(col.r, col.g, col.b, 0.40 * k * (1.0 - t2)), 1.5)
	return true


func _draw_ellipse(center: Vector2, rx: float, ry: float, col: Color, segs: int = 22) -> void:
	var pts := PackedVector2Array()
	for i in range(segs):
		var a := TAU * float(i) / float(segs)
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	draw_colored_polygon(pts, col)


func _draw_night_light_pools(cam_x: float) -> void:
	# 밤: 횃불·모닥불이 지면에 떨어뜨리는 빛 풀 (플레이 레이어 뒤 → 캐릭터 위치가 즉시 읽힘)
	if phase != Phase.NIGHT:
		return
	var view_l := cam_x - 780.0
	var view_r := cam_x + 780.0
	var torch_list := get_torches()
	var drawn_pools := 0
	for i in range(torch_list.size()):
		if drawn_pools >= 5:
			break
		var tr: Dictionary = torch_list[i]
		var tx := float(tr["x"])
		if tx < view_l - 140.0 or tx > view_r + 140.0:
			continue
		var kind := str(tr.get("kind", "warm"))
		var fk := get_torch_flicker(i)
		var rad := READ_NIGHT_POOL_RADIUS * float(tr.get("size", 1.0)) * (0.86 + 0.14 * fk)
		var base := READ_NIGHT_POOL_COL
		if kind == "purple":
			base = Color(0.55, 0.32, 0.86, 0.11)
		elif kind == "jade":
			base = Color(0.30, 0.80, 0.72, 0.12)
		_read_stats_inc("pool")
		drawn_pools += 1
		_draw_ellipse(Vector2(tx, ground_y + 1.0), rad, 26.0, Color(base.r, base.g, base.b, base.a * (0.8 + 0.2 * fk)), 14)
	var tcx := float(town_center.get("x", 0.0))
	if tcx >= view_l - 160.0 and tcx <= view_r + 160.0:
		_read_stats_inc("pool")
		_draw_ellipse(Vector2(tcx, ground_y + 1.0), READ_NIGHT_POOL_RADIUS * 1.35, 28.0, Color(1.0, 0.72, 0.36, 0.14), 14)


func get_readability_config() -> Dictionary:
	return {
		"char_scale": READ_CHAR_SCALE, "dokkaebi_scale": READ_DOKKAEBI_SCALE,
		"prince_scale": READ_PRINCE_SCALE, "general_scale": READ_GENERAL_SCALE,
		"outline_boxes": false,
		"rim_day": READ_RIM_DAY, "rim_night": READ_RIM_NIGHT, "rim_dusk": READ_RIM_DUSK,
		"shadow_day": READ_SHADOW_DAY, "shadow_night": READ_SHADOW_NIGHT,
		"night_min_luma": READ_NIGHT_MIN_LUMA,
		"pine_fog_day": READ_PINE_FOG_DAY, "pine_fog_night": READ_PINE_FOG_NIGHT,
		"pine_fog_top": READ_PINE_FOG_TOP, "pine_fog_bottom": READ_PINE_FOG_BOTTOM,
		"water_streak_moon": READ_WATER_STREAK_MOON, "water_streak_lamp": READ_WATER_STREAK_LAMP,
		"water_streak_reach": READ_WATER_STREAK_REACH,
		"night_pool_col": READ_NIGHT_POOL_COL, "night_pool_radius": READ_NIGHT_POOL_RADIUS,
		"interact_pulse_radius": READ_INTERACT_PULSE_RADIUS,
		"role_colors": READ_ROLE_COLORS,
	}


func _draw() -> void:
	_play_nameplate_count = 0
	read_frame_nameplates = []
	read_frame_nameplate_rects = []
	read_frame_np_flat = PackedFloat32Array()
	bg_v2_frame_draws = 0
	read_frame_stats = {"shadow": 0, "outline": 0, "rim": 0, "sparkle": 0, "pulse": 0, "pool": 0, "streak": 0, "tf_leaked": 0, "sheet_total": 0, "sheet_prince": 0, "sheet_peasant": 0, "sheet_farmer": 0, "sheet_builder": 0, "sheet_archer": 0, "sheet_officer": 0, "sheet_general": 0, "sheet_dokkaebi": 0, "dokkaebi_club": 0, "dokkaebi_daggers": 0, "dokkaebi_eye_glow": 0, "prince_seat_line": 0, "nameplate_overlap_skip": 0}
	_char_tf_on = false
	var cam_x: float = cam.position.x if cam != null else king_x
	# Sprint 31 (37번): 화면 비율과 무관하게 좌우 빈틈이 없도록 실제 뷰포트 논리 폭 기준으로 덮는다 (헤드리스 = 기존 1560 기준선)
	var _half_w := get_visible_world_half_width(60.0)
	var view_l := cam_x - _half_w
	var view_w := _half_w * 2.0
	var view_r := view_l + view_w
	var _yspan := get_visible_world_y_span(120.0)
	# Sprint 30: 화면 밖 개체 그리기 컬링용 경계 (여유 150px)
	_view_l_f = view_l - 150.0
	_view_r_f = view_l + view_w + 150.0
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
	# Sprint 23: 섬별 지형 색감 (ground 팔레트)
	var gr_v: Variant = region.get("ground", {})
	if gr_v is Dictionary and not (gr_v as Dictionary).is_empty():
		var grd: Dictionary = gr_v
		var gca: Array = grd.get("grass", [])
		var gso: Array = grd.get("soil", [])
		var gde: Array = grd.get("deep", [])
		if gca.size() >= 3:
			grass_col = Color(float(gca[0]), float(gca[1]), float(gca[2]))
		if gso.size() >= 3:
			soil_col = Color(float(gso[0]), float(gso[1]), float(gso[2]))
		if gde.size() >= 3:
			deep_col = Color(float(gde[0]), float(gde[1]), float(gde[2]))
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

	# Sprint 30 (31번 프로토타입) → Sprint 31 (39번 본격 적용): 차분한 바탕 — 하늘·산·땅 채도를 단계별로 가라앉혀
	# 포인트 컬러(엽전·어보 금빛 · 귀문 보랏빛 · 횃불 따뜻한 빛 · 장군 청록 깃발 · 단청)가 또렷하게 살도록 전 섬·전 시간대 일관 적용
	var mute_gfx := _s31_phase_mute()
	sky_top = sky_top.lerp(Color(0.46, 0.50, 0.54), mute_gfx)
	sky_bot = sky_bot.lerp(Color(0.68, 0.71, 0.72), mute_gfx)
	mtn_far = mtn_far.lerp(Color(0.44, 0.48, 0.50), mute_gfx)
	mtn_mid = mtn_mid.lerp(Color(0.38, 0.42, 0.42), mute_gfx)
	mtn_near = mtn_near.lerp(Color(0.30, 0.36, 0.32), mute_gfx)
	grass_col = grass_col.lerp(Color(0.36, 0.42, 0.32), mute_gfx * 0.9)
	soil_col = soil_col.lerp(Color(0.34, 0.28, 0.24), mute_gfx * 0.5)
	deep_col = deep_col.lerp(Color(0.22, 0.19, 0.18), mute_gfx * 0.35)

	# ---------------- 1. Sky, celestial, clouds ----------------
	# Sprint 14: 붉은 달(당일 밤)·전날 징조·보복 웨이브·비에 따른 하늘 색 변화
	var blood_moon_night := phase == Phase.NIGHT and is_blood_moon_night()
	var blood_moon_eve := phase == Phase.DAY and day > 1 and is_blood_moon_eve(day)
	if blood_moon_night:
		sky_top = Color(0.22, 0.06, 0.12)
		sky_bot = Color(0.52, 0.14, 0.16)
		mtn_far = Color(0.34, 0.12, 0.18)
		mtn_mid = Color(0.26, 0.09, 0.14)
		mtn_near = Color(0.16, 0.08, 0.10)
		grass_col = grass_col.darkened(0.55).lerp(Color(0.30, 0.16, 0.12), 0.35)
	elif blood_moon_eve:
		var rc_eve: Array = balance.get_value("blood_moon", "eve_sky_tint", [0.42, 0.22, 0.30])
		if rc_eve.size() >= 3:
			sky_top = sky_top.lerp(Color(float(rc_eve[0]), float(rc_eve[1]), float(rc_eve[2])), 0.42)
			sky_bot = sky_bot.lerp(Color(0.74, 0.46, 0.42), 0.28)
			mtn_far = mtn_far.lerp(Color(0.36, 0.22, 0.28), 0.30)
	if retaliation_timer > 0.0:
		var rt_cfg: Dictionary = balance.get_value("wave_scaling", "retaliation", {})
		var rt_a := clampf(retaliation_timer / maxf(0.1, float(rt_cfg.get("sky_red_sec", 7.0))), 0.0, 1.0)
		sky_top = sky_top.lerp(Color(0.54, 0.08, 0.08), 0.58 * rt_a)
		sky_bot = sky_bot.lerp(Color(0.88, 0.28, 0.16), 0.52 * rt_a)
	if rain_intensity > 0.01:
		sky_top = sky_top.darkened(0.16 * rain_intensity)
		sky_bot = sky_bot.darkened(0.10 * rain_intensity)
	if not _bg_v2_on():
		var bands := 8
		var band_top := minf(-260.0, _yspan.x)
		var band_h := (ground_y - band_top) / float(bands)
		for b in range(bands):
			var t := float(b) / float(bands - 1)
			draw_rect(Rect2(view_l, band_top + b * band_h, view_w, band_h + 2.0), sky_top.lerp(sky_bot, t))

		if phase == Phase.NIGHT:
			for i in range(34):
				var sx := cam_x - 760.0 + fmod(float((i * 211) % 1520), 1520.0)
				var sy := 26.0 + float((i * 97) % 240)
				var tw := 0.5 + 0.5 * sin(anim_time * 1.7 + float(i))
				draw_rect(Rect2(sx, sy, 2, 2), Color(0.90, 0.92, 1.0, 0.30 + 0.40 * tw))
			if blood_moon_night:
				# 붉은 달 밤: 핏빛 융기 있는 하늘과 구름
				draw_rect(Rect2(view_l, -260.0, view_w, ground_y + 260.0), Color(0.50, 0.06, 0.08, 0.16))
				for i in range(5):
					var clr_x := cam_x - 900.0 + fmod(float(i * 470) + anim_time * (5.0 + float(i)), 1900.0)
					draw_rect(Rect2(clr_x, 60.0 + float((i * 41) % 90), 210.0, 12.0), Color(0.34, 0.08, 0.12, 0.38))
			else:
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
				draw_circle(Vector2(cel_x, 118), 86, Color(0.96, 0.16, 0.10, 0.14))
				draw_circle(Vector2(cel_x, 118), 56, Color(0.96, 0.20, 0.12, 0.20))
				draw_circle(Vector2(cel_x, 118), 34, Color(0.94, 0.24, 0.16, 0.45))
				moon_col = Color(0.98, 0.34, 0.24)
			draw_circle(Vector2(cel_x, 118), 26, moon_col)
			draw_circle(Vector2(cel_x + 10, 112), 22, sky_top.lerp(sky_bot, 0.35))
		else:
			draw_circle(Vector2(cel_x, 130), 32, Color(1.0, 0.90, 0.52, 0.26))
			draw_circle(Vector2(cel_x, 130), 20, Color(1.0, 0.94, 0.68))
		if blood_moon_eve:
			_draw_eve_crows(cam_x)
		elif phase == Phase.NIGHT and is_blood_moon_night():
			# 붉은 달 밤에는 어두운 까마귀 무리가 달을 돈다
			_draw_eve_crows(cam_x, true)
	if _bg_v2_on():
		_draw_bg_v2_sky(cam_x, view_l, view_r)
		if blood_moon_eve:
			_draw_eve_crows(cam_x)
		elif phase == Phase.NIGHT and blood_moon_night:
			_draw_eve_crows(cam_x, true)

	# ---------------- 2. Parallax mountains, fog, silhouettes (Sprint 14: 5층 패럴랙스) ----------------
	if not _bg_v2_on():
		# 0층: 가장 먼 능선 (f=0.12)
		var off_ultra := fmod(cam_x * 0.12, 460.0)
		for i in range(-4, 5):
			var sx0 := cam_x + float(i) * 460.0 - off_ultra
			var idx0 := int(round((cam_x * 0.12 + float(i) * 460.0 - off_ultra) / 460.0))
			var h0 := 180.0 + float(abs(idx0 * 53) % 70)
			var ultra_col: Color = mtn_far.lerp(sky_bot, 0.52)
			draw_colored_polygon(PackedVector2Array([
				Vector2(sx0 - 340.0, ground_y - 90.0), Vector2(sx0 - 60.0, ground_y - h0 * 0.72),
				Vector2(sx0 + 40.0, ground_y - h0), Vector2(sx0 + 340.0, ground_y - 90.0),
			]), ultra_col)
		# 1층: 먼 산 (f=0.25)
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

	# Sprint 24: 11) 섬별 배경 차별화 (유배도 안개·바다 / 단풍 능선 / 갯벌 성곽 / 폐허 한양)
	if not _bg_v2_on():
		_draw_island_bg_layer(cam_x, view_l, view_w, sky_bot, mtn_far, mtn_mid, mtn_near)
	# Sprint 31 (39번): 원경 한옥 처마 실루엣 + 섬별 수평선 안개 띠(3겹) — 전 섬 일관된 다층 배경
	if not _bg_v2_on():
		_draw_s31_horizon_haze(cam_x, view_l, view_w, sky_bot, mtn_mid)
	if _bg_v2_on():
		_draw_bg_v2_mountains(cam_x, view_l, view_r)
		_draw_bg_v2_pine_mid(cam_x, view_l, view_r)
		_draw_bg_v2_pine_frame(cam_x, view_l)

	if not _bg_v2_on():
		# Ground strata
		draw_rect(Rect2(view_l, ground_y, view_w, 18.0), grass_col)
		draw_rect(Rect2(view_l, ground_y + 18.0, view_w, 32.0), soil_col)
		draw_rect(Rect2(view_l, ground_y + 50.0, view_w, maxf(330.0, _yspan.y - ground_y - 50.0)), deep_col)
		if winter:
			draw_rect(Rect2(view_l, ground_y, view_w, 6.0), Color(0.96, 0.98, 1.0, 0.85))
		for i in range(-5, 6):
			var tx := cam_x - fmod(cam_x, 260.0) + float(i) * 260.0 + 60.0
			draw_rect(Rect2(tx, ground_y - 5.0, 3.0, 5.0), grass_col.darkened(0.22))
			draw_rect(Rect2(tx + 7.0, ground_y - 4.0, 3.0, 4.0), grass_col.darkened(0.22))
	if _bg_v2_on():
		_draw_bg_v2_ground(cam_x, view_l, view_r, season_idx, winter)

	# 4층: 중경 나무·랜드마크 실루엣 (f=0.82) — 반복되지 않는 타일 변주
	if not _bg_v2_on():
		_draw_midground_layer(cam_x, mtn_near, season_idx, winter)
	# 지면 질감·타일 변주 (풀·꽃·돌·흙·오솔길)
	if not _bg_v2_on():
		_draw_ground_details(view_l, view_w, cam_x, grass_col, soil_col, deep_col, season_idx, winter)
	# Sprint 21: 영토 안/밖 바닥 배경 구분 (안 = 따뜻한 흙빛 + 디딤돌 · 밖 = 어두운 들판 · 경계 표지)
	_draw_territory(view_l, view_w)
	# 나뭇잎 사이 빛줄기 (god rays)
	if bool(balance.get_value("background", "god_rays", true)) and (phase == Phase.DAY or phase == Phase.DAWN_SUMMARY or phase == Phase.DUSK_WARNING) and rain_intensity < 0.4:
		_draw_god_rays(view_l, view_w, cam_x)

	# ---------------- 3. World entities ----------------
	# Sprint 30 (31번): 한정 포인트 컬러 — 귀문(도깨비불)의 보랏빛 호흡 글로우를 세계 개체 뒤에 깔아 준다
	_draw_accent_glows(cam_x)
	# 3.0 Sprint 14: 사냥터·방랑자 캠프 표식 + 숲·기력 회복 지점
	_draw_hunting_grounds_and_camps()
	_draw_forests()
	_draw_stamina_spots()
	for p in portals:
		var px := float(p["x"])
		if p.get("destroyed", false):
			draw_rect(Rect2(px - 22.0, ground_y - 16.0, 44.0, 16.0), Color(0.30, 0.26, 0.30))
			_draw_nameplate(px, ground_y - 26.0, "귀문(파괴)", Color(0.75, 0.75, 0.75))
		else:
			var pulse := 0.72 + 0.08 * sin(anim_time * 3.0 + px)
			# Sprint 33: 큰 귀문 — 외곽선 + 기둥·상인방·문 3단 명암 분리 + 보랏빛 림라이트
			_draw_char_shadow(px, 40.0, ground_y, 3.6)
			draw_circle(Vector2(px, ground_y - 60.0), 52.0, Color(0.56, 0.18, 0.68, 0.10))
			draw_rect(Rect2(px - 28.0, ground_y - 118.0, 12.0, 118.0), Color(0.22, 0.08, 0.26))
			draw_rect(Rect2(px - 28.0, ground_y - 118.0, 4.0, 118.0), Color(0.46, 0.20, 0.54))
			draw_rect(Rect2(px + 16.0, ground_y - 118.0, 12.0, 118.0), Color(0.34, 0.13, 0.40))
			draw_rect(Rect2(px + 22.0, ground_y - 118.0, 6.0, 118.0), Color(0.54, 0.24, 0.62))
			draw_rect(Rect2(px - 36.0, ground_y - 130.0, 72.0, 16.0), Color(0.13, 0.05, 0.17))
			draw_rect(Rect2(px - 36.0, ground_y - 130.0, 72.0, 4.0), Color(0.42, 0.18, 0.48))
			draw_rect(Rect2(px - 30.0, ground_y - 123.0, 60.0, 2.0), Color(0.80, 0.48, 0.96, 0.75))
			draw_rect(Rect2(px - 16.0, ground_y - 110.0, 32.0, 110.0), Color(0.18, 0.05, 0.24))
			draw_rect(Rect2(px - 13.0, ground_y - 107.0, 26.0, 107.0), Color(0.58, 0.19, 0.72, pulse))
			draw_rect(Rect2(px - 8.0, ground_y - 86.0, 16.0, 12.0), Color(0.86, 0.58, 0.98, 0.60))
			draw_arc(Vector2(px, ground_y - 58.0), 18.0 + 2.0 * sin(anim_time * 2.2 + px), 0.0, TAU, 16, Color(0.92, 0.74, 1.0, 0.38), 2.0)
			_draw_char_rim(px, ground_y - 130.3, 33.0)
			_draw_nameplate(px, ground_y - 140.0, "귀문", Color(0.95, 0.65, 1.0))
			# HP bar
			var hp_ratio := clampf(float(p["hp"]) / maxf(1.0, float(p["max_hp"])), 0.0, 1.0)
			draw_rect(Rect2(px - 30.0, ground_y - 152.0, 60.0, 4.0), Color(0.12, 0.06, 0.14))
			draw_rect(Rect2(px - 30.0, ground_y - 152.0, 60.0 * hp_ratio, 4.0), Color(0.80, 0.44, 0.96))

	# 3a2. Sprint 17: 1차 작은 귀문 (기존 큰 귀문과 본진의 중간) — 낮 미션 목표
	for g in small_gates:
		var sgx := float(g["x"])
		if not _is_in_draw_view(sgx, 260.0):
			continue
		if bool(g.get("destroyed", false)):
			draw_rect(Rect2(sgx - 18.0, ground_y - 12.0, 36.0, 12.0), Color(0.30, 0.26, 0.30))
			_draw_nameplate(sgx, ground_y - 22.0, "작은 귀문 (봉쇄됨)", Color(0.76, 0.78, 0.72))
		else:
			var sg_pulse := 0.68 + 0.10 * sin(anim_time * 3.4 + sgx)
			# Sprint 33: 작은 귀문 — 외곽선 + 기둥·상인방·문 명암 분리 + 림라이트
			_draw_char_shadow(sgx, 28.0, ground_y, 3.2)
			draw_circle(Vector2(sgx, ground_y - 42.0), 34.0, Color(0.56, 0.18, 0.68, 0.10))
			draw_rect(Rect2(sgx - 20.0, ground_y - 78.0, 8.0, 78.0), Color(0.24, 0.09, 0.28))
			draw_rect(Rect2(sgx - 20.0, ground_y - 78.0, 3.0, 78.0), Color(0.46, 0.20, 0.54))
			draw_rect(Rect2(sgx + 12.0, ground_y - 78.0, 8.0, 78.0), Color(0.34, 0.14, 0.40))
			draw_rect(Rect2(sgx + 16.0, ground_y - 78.0, 4.0, 78.0), Color(0.54, 0.26, 0.64))
			draw_rect(Rect2(sgx - 26.0, ground_y - 88.0, 52.0, 12.0), Color(0.14, 0.05, 0.18))
			draw_rect(Rect2(sgx - 26.0, ground_y - 88.0, 52.0, 3.0), Color(0.44, 0.20, 0.50))
			draw_rect(Rect2(sgx - 22.0, ground_y - 83.0, 44.0, 1.6), Color(0.82, 0.52, 0.98, 0.7))
			draw_rect(Rect2(sgx - 11.0, ground_y - 74.0, 22.0, 74.0), Color(0.20, 0.06, 0.26))
			draw_rect(Rect2(sgx - 9.0, ground_y - 73.0, 18.0, 73.0), Color(0.60, 0.22, 0.74, sg_pulse))
			draw_rect(Rect2(sgx - 5.0, ground_y - 56.0, 10.0, 9.0), Color(0.88, 0.62, 0.99, 0.55))
			_draw_char_rim(sgx, ground_y - 88.3, 24.0)
			_draw_nameplate(sgx, ground_y - 96.0, "작은 귀문", Color(0.98, 0.74, 1.0))
			var sg_ratio := clampf(float(g["hp"]) / maxf(1.0, float(g["max_hp"])), 0.0, 1.0)
			draw_rect(Rect2(sgx - 24.0, ground_y - 108.0, 48.0, 4.0), Color(0.12, 0.06, 0.14))
			draw_rect(Rect2(sgx - 24.0, ground_y - 108.0, 48.0 * sg_ratio, 4.0), Color(0.86, 0.56, 0.98))
			_draw_nameplate(sgx, ground_y - 120.0, "HP %d/%d" % [int(g["hp"]), int(g["max_hp"])], Color(0.86, 0.76, 0.96))

	# 3b. Town center (본진: 모닥불 -> 궁궐 문 -> 궁궐)
	_draw_town_center()

	# 3c. Hojo Treasury Vault Keeper (호조 금고지기) — Sprint 33: 외곽선·그림자·금고 명암 분리
	_draw_char_shadow(vault_x, 19.0, ground_y, 3.0)
	draw_rect(Rect2(vault_x - 14.0, ground_y - 36.0, 28.0, 36.0), Color(0.34, 0.40, 0.54))
	draw_rect(Rect2(vault_x - 14.0, ground_y - 36.0, 7.0, 36.0), Color(0.20, 0.24, 0.36))
	draw_rect(Rect2(vault_x + 8.0, ground_y - 34.0, 6.0, 32.0), Color(0.46, 0.54, 0.70))
	draw_rect(Rect2(vault_x - 18.0, ground_y - 44.0, 36.0, 10.0), Color(0.13, 0.16, 0.25))
	draw_rect(Rect2(vault_x - 18.0, ground_y - 44.0, 36.0, 2.4), Color(0.44, 0.52, 0.66))
	draw_rect(Rect2(vault_x - 5.0, ground_y - 29.0, 10.0, 10.0), _read_char_col(Color(1.0, 0.86, 0.36)))
	draw_rect(Rect2(vault_x - 2.5, ground_y - 26.5, 5.0, 5.0), _read_char_col(Color(0.34, 0.46, 0.70)))
	_draw_char_rim(vault_x, ground_y - 44.4, 18.0)
	_draw_interact_pulse(vault_x, ground_y - 2.0, 24.0, Color(1.0, 0.86, 0.44))
	_draw_nameplate(vault_x, ground_y - 50.0, "호조 금고지기" if (vault_coins == 0 and vault_jades == 0) else "금고(엽%d·옥%d)" % [vault_coins, vault_jades], Color(0.84, 0.92, 1.0))

	# 3d. Hidden Old Tree (고목)
	var tree_x := float(hidden_tree["x"])
	var tree_canopy := Color(0.18, 0.58, 0.42) if hidden_tree.get("opened", false) else (Color(0.42, 0.36, 0.20) if season_idx == 2 else (Color(0.72, 0.76, 0.80) if winter else Color(0.24, 0.38, 0.22)))
	_draw_char_shadow(tree_x, 34.0, ground_y, 3.4)
	draw_rect(Rect2(tree_x - 16.0, ground_y - 96.0, 32.0, 96.0), Color(0.38, 0.26, 0.15))
	draw_rect(Rect2(tree_x - 16.0, ground_y - 96.0, 8.0, 96.0), Color(0.24, 0.16, 0.09))
	draw_rect(Rect2(tree_x + 8.0, ground_y - 94.0, 6.0, 94.0), Color(0.48, 0.34, 0.20))
	draw_rect(Rect2(tree_x - 44.0, ground_y - 134.0, 88.0, 44.0), tree_canopy)
	draw_rect(Rect2(tree_x - 44.0, ground_y - 134.0, 88.0, 8.0), tree_canopy.lightened(0.10))
	draw_rect(Rect2(tree_x - 44.0, ground_y - 98.0, 88.0, 8.0), tree_canopy.darkened(0.24))
	draw_rect(Rect2(tree_x - 28.0, ground_y - 156.0, 56.0, 26.0), tree_canopy.lightened(0.16))
	_draw_char_rim(tree_x, ground_y - 156.4, 28.0)
	if not hidden_tree.get("opened", false):
		draw_circle(Vector2(tree_x - 24.0, ground_y - 120.0 + sin(anim_time * 3.0) * 6.0), 4.0, Color(0.65, 1.0, 0.65))
		draw_circle(Vector2(tree_x + 26.0, ground_y - 106.0 + cos(anim_time * 2.7) * 6.0), 4.0, Color(0.65, 1.0, 0.65))
		_draw_interact_pulse(tree_x, ground_y - 2.0, 30.0, Color(1.0, 0.86, 0.44))
	_draw_nameplate(tree_x, ground_y - 164.0, "고목(완료)" if hidden_tree.get("opened", false) else "고목(%d)" % int(hidden_tree["cost"]), Color(0.72, 1.0, 0.78))
	if not hidden_tree.get("opened", false):
		_draw_cost_pips(tree_x, ground_y - 194.0, int(hidden_tree["coins"]), int(hidden_tree["cost"]))

	# 3e. Shops (기와 가판대) — Sprint 33 가독성: 벽·문·기둥·지붕 명암 분리 + 외곽선 + 림라이트
	for s in shops:
		var sx := float(s["x"])
		_draw_char_shadow(sx, 28.0, ground_y, 3.2)
		# 벽(밝은 흙벽) · 기둥(어두운 목재) · 문(어두운 개구부 + 금빛 문틀)
		draw_rect(Rect2(sx - 24.0, ground_y - 44.0, 48.0, 44.0), Color(0.62, 0.48, 0.32))
		draw_rect(Rect2(sx - 24.0, ground_y - 44.0, 9.0, 44.0), Color(0.38, 0.26, 0.14))
		draw_rect(Rect2(sx + 15.0, ground_y - 44.0, 9.0, 44.0), Color(0.44, 0.32, 0.18))
		draw_rect(Rect2(sx - 7.0, ground_y - 32.0, 16.0, 32.0), Color(0.13, 0.09, 0.07))
		draw_rect(Rect2(sx - 7.0, ground_y - 32.0, 16.0, 2.0), Color(0.86, 0.70, 0.34))
		draw_rect(Rect2(sx - 24.0, ground_y - 44.0, 48.0, 3.0), Color(0.16, 0.11, 0.08))
		# 기와 지붕: 아래 그늘 → 위 밝음 + 처마 하이라이트
		draw_rect(Rect2(sx - 28.0, ground_y - 52.0, 56.0, 10.0), Color(0.13, 0.16, 0.24))
		draw_rect(Rect2(sx - 20.0, ground_y - 60.0, 40.0, 10.0), Color(0.24, 0.28, 0.39))
		draw_rect(Rect2(sx - 20.0, ground_y - 60.0, 40.0, 2.0), Color(0.48, 0.54, 0.68))
		_draw_char_rim(sx, ground_y - 60.3, 20.0)
		_draw_interact_pulse(sx, ground_y - 2.0, 22.0, Color(1.0, 0.86, 0.44))
		_draw_nameplate(sx, ground_y - 66.0, str(s["label"]), Color(1.0, 0.94, 0.76))
		_draw_cost_pips(sx, ground_y - 96.0, int(s["stock"]), get_effective_tool_cost(int(s["cost"])))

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

	# 3g. Walls (흙더미 -> 목책 -> 석벽 Lv.2/3) + torches · Sprint 21: 귀문 너머 외성 확장 슬롯
	for w in walls:
		var wx := float(w["x"])
		if not _is_in_draw_view(wx, 260.0):
			continue
		var tier := int(w["tier"])
		var w_outer := bool(w.get("outer", false))
		var torch_y := ground_y - 56.0
		if w_outer and tier == 0 and not is_outer_wall_unlocked(w):
			# 잠긴 외성 터 — 돌 표지 + 해금 조건
			draw_rect(Rect2(wx - 26.0, ground_y - 8.0, 52.0, 8.0), Color(0.30, 0.28, 0.26))
			draw_rect(Rect2(wx - 12.0, ground_y - 26.0, 24.0, 18.0), Color(0.44, 0.42, 0.40))
			draw_rect(Rect2(wx - 12.0, ground_y - 26.0, 24.0, 3.0), Color(0.54, 0.52, 0.50))
			_draw_nameplate(wx, ground_y - 34.0, "%s (잠김)" % str(w.get("label", "외성 터")), Color(0.72, 0.68, 0.62))
			_draw_nameplate(wx, ground_y - 52.0, get_outer_wall_lock_reason(w), Color(0.86, 0.62, 0.52))
			continue
		if tier == 0:
			var t1_cost := _get_wall_upgrade_cost(1, w_outer)
			draw_colored_polygon(PackedVector2Array([
				Vector2(wx - 22.0, ground_y),
				Vector2(wx, ground_y - 20.0),
				Vector2(wx + 22.0, ground_y),
			]), Color(0.48, 0.38, 0.26))
			_draw_nameplate(wx, ground_y - 26.0, ("%s(%d)" % [str(w.get("label", "외성 터")), t1_cost]) if w_outer else "흙더미(%d)" % t1_cost, Color(0.92, 0.85, 0.70))
			if w_outer:
				_draw_nameplate(wx, ground_y - 42.0, "영토 확장 · 귀문 봉인됨", Color(0.98, 0.86, 0.46))
			_draw_cost_pips(wx, ground_y - 60.0 if w_outer else ground_y - 56.0, int(w["coins"]), t1_cost)
			continue
		if tier == 1:
			# Sprint 33: 목책 — 접지 그림자 + 외곽선 + 기둥 밝은/어두운 면 + 가로대
			_draw_char_shadow(wx, 21.0, ground_y, 3.0)
			for px in [-12, -4, 4, 12]:
				draw_rect(Rect2(wx + float(px) - 3.0, ground_y - 52.0, 6.0, 52.0), Color(0.56, 0.38, 0.18))
				draw_rect(Rect2(wx + float(px) - 3.0, ground_y - 52.0, 2.0, 52.0), Color(0.82, 0.62, 0.32))
				draw_colored_polygon(PackedVector2Array([Vector2(wx + float(px) - 3.0, ground_y - 52.0), Vector2(wx + float(px), ground_y - 57.0), Vector2(wx + float(px) + 3.0, ground_y - 52.0)]), Color(0.78, 0.58, 0.30))
			draw_rect(Rect2(wx - 20.0, ground_y - 34.0, 40.0, 5.0), Color(0.38, 0.24, 0.11))
			draw_rect(Rect2(wx - 20.0, ground_y - 34.0, 40.0, 1.8), Color(0.66, 0.46, 0.22))
			_draw_char_rim(wx, ground_y - 52.3, 15.0)
			_draw_nameplate(wx, ground_y - 58.0, ("%s 목책" % str(w.get("label", "외성"))) if w_outer else "목책", Color(1.0, 0.90, 0.70))
			torch_y = ground_y - 60.0
			var next_cost := _get_wall_upgrade_cost(2, w_outer)
			if can_upgrade_wall_to(2):
				_draw_cost_pips(wx, ground_y - 88.0, int(w["coins"]), next_cost)
			else:
				_draw_nameplate(wx, ground_y - 80.0, "본진 2단계", Color(0.90, 0.62, 0.56))
		else:
			var h := 74.0 if tier == 2 else 98.0
			# Sprint 33: 석벽 — 외곽선 + 밝은 면/왼쪽 그늘/오른쪽 하이라이트 + 줄눈 + 총안(밝은 상단·어두운 옆면)
			_draw_char_shadow(wx, 22.0, ground_y, 3.4)
			draw_rect(Rect2(wx - 18.0, ground_y - h, 36.0, h), Color(0.60, 0.62, 0.67))
			draw_rect(Rect2(wx - 18.0, ground_y - h, 10.0, h), Color(0.36, 0.38, 0.44))
			draw_rect(Rect2(wx + 10.0, ground_y - h, 8.0, h), Color(0.76, 0.78, 0.82))
			draw_rect(Rect2(wx - 18.0, ground_y - h, 36.0, 2.6), Color(0.88, 0.90, 0.94))
			draw_rect(Rect2(wx - 18.0, ground_y - 9.0, 36.0, 9.0), Color(0.30, 0.32, 0.37))
			for sy in range(1, 4):
				draw_rect(Rect2(wx - 16.0 + float(sy % 2) * 8.0, ground_y - h + float(sy) * h / 4.0, 14.0, 1.4), Color(0.28, 0.30, 0.35, 0.65))
			for cx in [-16, 0, 12]:
				draw_rect(Rect2(wx + float(cx), ground_y - h - 8.0, 8.0, 8.0), Color(0.80, 0.82, 0.86))
				draw_rect(Rect2(wx + float(cx), ground_y - h - 8.0, 2.4, 8.0), Color(0.52, 0.54, 0.60))
			_draw_char_rim(wx, ground_y - h - 8.3, 16.0)
			# damage indicator cracks / hp bar
			var w_ratio := clampf(float(w["hp"]) / maxf(1.0, float(w["max_hp"])), 0.0, 1.0)
			if w_ratio < 0.999:
				draw_rect(Rect2(wx - 20.0, ground_y - h - 20.0, 40.0, 4.0), Color(0.12, 0.10, 0.10))
				draw_rect(Rect2(wx - 20.0, ground_y - h - 20.0, 40.0 * w_ratio, 4.0), Color(0.84, 0.72, 0.42) if w_ratio > 0.35 else Color(0.92, 0.38, 0.32))
			_draw_nameplate(wx, ground_y - h - 14.0, (("%s 석벽 Lv.%d" % [str(w.get("label", "외성")), tier]) if w_outer else "석벽 Lv.%d" % tier), Color(0.90, 0.94, 1.0))
			torch_y = ground_y - h - 4.0
			if tier < 3:
				if can_upgrade_wall_to(tier + 1):
					_draw_cost_pips(wx, ground_y - h - 44.0, int(w["coins"]), _get_wall_upgrade_cost(tier + 1, w_outer))
				else:
					_draw_nameplate(wx, ground_y - h - 36.0, "본진 2단계", Color(0.90, 0.62, 0.56))
		# (Sprint 13: 성벽 횃불은 _draw_torches()에서 flicker·glow·물반사와 함께 그린다)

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
			# Sprint 33: 망루 — 접지 그림자 + 외곽선 + 기둥·가새·지붕 명암 분리 + 림라이트
			_draw_char_shadow(tx2, 27.0, ground_y, 3.2)
			draw_rect(Rect2(tx2 - 14.0, ground_y - th, 8.0, th), Color(0.40, 0.27, 0.14))
			draw_rect(Rect2(tx2 + 6.0, ground_y - th, 8.0, th), Color(0.66, 0.47, 0.25))
			draw_line(Vector2(tx2 - 10.0, ground_y - th + 16.0), Vector2(tx2 + 10.0, ground_y - 14.0), Color(0.44, 0.30, 0.16), 2.4)
			draw_line(Vector2(tx2 + 10.0, ground_y - th + 16.0), Vector2(tx2 - 10.0, ground_y - 14.0), Color(0.38, 0.25, 0.13), 2.4)
			draw_rect(Rect2(tx2 - 22.0, ground_y - th - 8.0, 44.0, 12.0), Color(0.28, 0.19, 0.11))
			draw_rect(Rect2(tx2 - 22.0, ground_y - th - 8.0, 44.0, 3.0), Color(0.62, 0.44, 0.24))
			draw_rect(Rect2(tx2 - 26.0, ground_y - th - 26.0, 52.0, 10.0), Color(0.12, 0.15, 0.23))
			draw_rect(Rect2(tx2 - 16.0, ground_y - th - 16.0, 32.0, 8.0), Color(0.24, 0.27, 0.36))
			draw_rect(Rect2(tx2 - 26.0, ground_y - th - 26.0, 52.0, 2.2), Color(0.44, 0.50, 0.62))
			_draw_char_rim(tx2, ground_y - th - 26.3, 25.0)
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
		if wx < _view_l_f or wx > _view_r_f:
			continue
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

	# 3k. Peddler (보부상 + 황금 봇짐) — 숲이 사라지면 떠난다
	var ped_x := float(peddler["x"])
	if get_peddler_active():
		_draw_char_shadow(ped_x, 20.0, ground_y, 3.0)
		_draw_interact_pulse(ped_x, ground_y - 2.0, 22.0, Color(1.0, 0.82, 1.0))
		draw_rect(Rect2(ped_x - 10.0, ground_y - 36.0, 20.0, 28.0), Color(0.56, 0.32, 0.62))
		draw_rect(Rect2(ped_x - 6.0, ground_y - 46.0, 12.0, 10.0), Color(0.96, 0.82, 0.68))
		draw_rect(Rect2(ped_x - 12.0, ground_y - 52.0, 24.0, 6.0), Color(0.18, 0.18, 0.22))
		draw_rect(Rect2(ped_x - 12.0, ground_y - 52.0, 24.0, 2.0), Color(0.30, 0.30, 0.36))
		draw_rect(Rect2(ped_x + 8.0, ground_y - 34.0, 16.0, 18.0), Color(0.96, 0.78, 0.24))
		draw_rect(Rect2(ped_x + 8.0, ground_y - 34.0, 5.0, 18.0), Color(0.78, 0.60, 0.16))
		draw_rect(Rect2(ped_x + 11.0, ground_y - 40.0, 10.0, 6.0), Color(0.86, 0.68, 0.20))
		draw_rect(Rect2(ped_x - 8.0, ground_y - 30.0, 4.0, 22.0), Color(0.44, 0.24, 0.50))
		_draw_nameplate(ped_x, ground_y - 56.0, "행상인 봇짐(%d)" % int(peddler["cost"]), Color(1.0, 0.82, 1.0))
		# Sprint 13: 보부상 근접 시 머리 위 말풍선 (무엇을·얼마에·어떻게)
		if is_near_peddler():
			_draw_peddler_bubble(ped_x)
	else:
		draw_rect(Rect2(ped_x - 18.0, ground_y - 6.0, 36.0, 5.0), Color(0.34, 0.28, 0.22))
		draw_rect(Rect2(ped_x - 4.0, ground_y - 12.0, 8.0, 6.0), Color(0.40, 0.32, 0.24))
		_draw_nameplate(ped_x, ground_y - 22.0, "행상인(떠남)", Color(0.68, 0.64, 0.68))

	# 3l. Shrine (오래된 성황당, Sprint 12)
	_draw_hidden_shrine()
	_draw_hidden_pieces()
	# 3m. Dice board (저잣거리 주사위, Sprint 12)
	_draw_dice_board()
	# 3m2. Sprint 13: 탐험 랜드마크 · 조선소(육상) · 탈것 발견 지대 · 이정표
	_draw_landmarks()
	_draw_region_landmark()
	_draw_shipyard()
	_draw_mount_sites()
	_draw_signposts()
	# 3m3. Sprint 14: 외곽 전초기지 · 삽살개 바위굴
	_draw_outposts()
	_draw_companion_site()
	_draw_sprint15_pois()
	# Sprint 24: 섬 고유 보장 옥 획득처 · 섬 고유 이벤트
	_draw_island_features()
	# 3m4. Sprint 17: 5배 확장 맵 탐험 이벤트 (화면 밖은 컬링)
	_draw_exploration_events()
	# 3m5. Sprint 18: 벌목 터 · 보부상 상시 NPC · 건축 진행률(목수 작업) · 비용 슬롯 채우기 연출
	_draw_cleared_lots()
	_draw_merchant()
	_draw_construction_progress()

	# 3n. Units with distinct pixel silhouettes + nameplates (Sprint 14: 직업별 디테일·작업/공격 프레임)
	for ui in range(units.size()):
		_draw_unit(units[ui], ui)

	# 3o. Fire Master (화포장) - Sprint 12
	_draw_fire_master()

	# 3p. Dokkaebi (variants: normal / swift / brute)
	for e in dokkaebis:
		_draw_dokkaebi(e)

	# 3q. Dropped Yeopjeon — Sprint 18: 물리 엽전(튀어 오른 높이 h만큼 위에 그린다)
	for c in dropped_coins:
		var c_h := float(c.get("h", 0.0))
		var c_cx := float(c["x"])
		var c_cy := ground_y - 8.0 - c_h
		draw_rect(Rect2(c_cx - maxf(4.0, 7.0 - c_h * 0.05), ground_y - 2.0, maxf(6.0, 14.0 - c_h * 0.1), 2.0), Color(0.06, 0.05, 0.05, 0.25))
		if str(c.get("kind", "")) == "reward":
			# Sprint 21: 귀속 엽전(도깨비가 줍지 않음) — 금빛 테두리로 일반 엽전과 구분
			draw_circle(Vector2(c_cx, c_cy), 12.0 + sin(anim_time * 5.0 + c_cx) * 1.5, Color(1.0, 0.86, 0.36, 0.18))
			draw_arc(Vector2(c_cx, c_cy), 11.0, 0.0, TAU, 14, Color(1.0, 0.90, 0.48, 0.75), 1.6)
		_draw_yeopjeon(Vector2(c_cx, c_cy), 8.0)
		# Sprint 33: 엽전 반짝임 (상시 마커 대신 가끔 트윙클)
		var c_tw := sin(anim_time * 4.2 + c_cx * 0.05 + float(c.get("age", 0.0)) * 2.0)
		if c_tw > 0.55:
			var spk := (c_tw - 0.55) / 0.45
			_read_stats_inc("sparkle")
			draw_line(Vector2(c_cx + 4.0, c_cy - 4.0), Vector2(c_cx + 4.0 + 6.0 * spk, c_cy - 4.0 - 6.0 * spk), Color(1.0, 0.97, 0.78, 0.9 * spk), 1.5)
			draw_line(Vector2(c_cx + 7.0 * spk, c_cy - 7.0), Vector2(c_cx - 1.0 * spk, c_cy - 7.0), Color(1.0, 0.97, 0.78, 0.75 * spk), 1.2)
		if bool(c.get("from_hit", false)) and float(c.get("age", 0.0)) < 0.9:
			var hx_a := float(c.get("age", 0.0)) / 0.9
			draw_arc(Vector2(c_cx, c_cy), 13.0 + hx_a * 22.0, 0.0, TAU, 14, Color(1.0, 0.88, 0.42, 0.85 * (1.0 - hx_a)), 2.2)
	# 3q0. Sprint 18: 비용 슬롯 채우기 연출 — 세자 → 대상 머리 위 빈 슬롯으로 엽전이 호를 그리며 날아간다
	for sf in slot_fly_fx:
		var s_age := float(sf.get("age", 0.0))
		if s_age < 0.0:
			continue
		var s_prog := clampf(s_age / maxf(0.05, float(sf.get("life", 0.36))), 0.0, 1.0)
		var s_x := lerpf(float(sf["from_x"]), float(sf["to_x"]), s_prog)
		var s_y := ground_y - 72.0 - sin(s_prog * PI) * 46.0
		if str(sf.get("kind", "coin")) == "jade":
			draw_circle(Vector2(s_x, s_y), 12.0, Color(0.42, 0.96, 0.72, 0.20))
			_draw_jade_gem(Vector2(s_x, s_y), 8.5)
		else:
			draw_circle(Vector2(s_x, s_y), 11.0, Color(1.0, 0.88, 0.42, 0.16))
			_draw_yeopjeon(Vector2(s_x, s_y), 7.0)
	for sb in slot_burst_fx:
		var b_prog := clampf(float(sb.get("age", 0.0)) / maxf(0.05, float(sb.get("life", 0.55))), 0.0, 1.0)
		var b_x := float(sb["x"])
		var b_tot := maxi(1, int(sb.get("total", 1)))
		var b_paid := clampi(int(sb.get("paid", b_tot)), 0, b_tot)
		var b_start := b_x - float(b_tot - 1) * 7.0
		for k in range(b_tot):
			if k < b_paid:
				_draw_yeopjeon(Vector2(b_start + float(k) * 14.0, ground_y - 84.0 - b_prog * 14.0), 5.5)
		draw_arc(Vector2(b_x, ground_y - 88.0), 16.0 + b_prog * 28.0, 0.0, TAU, 18, Color(1.0, 0.88, 0.42, 1.0 - b_prog), 2.5)
	# 3q2. Sprint 15: 떨어진 옥 (피격 드랍 · 회수/도깨비 탈취 대상)
	for jd in dropped_jades:
		var jdx := float(jd["x"])
		var bob := sin(anim_time * 4.0 + jdx) * 3.0
		draw_circle(Vector2(jdx, ground_y - 12.0 + bob), 16.0, Color(0.36, 0.95, 0.66, 0.16))
		draw_colored_polygon(PackedVector2Array([
			Vector2(jdx, ground_y - 24.0 + bob), Vector2(jdx + 9.0, ground_y - 13.0 + bob),
			Vector2(jdx, ground_y - 2.0 + bob), Vector2(jdx - 9.0, ground_y - 13.0 + bob),
		]), Color(0.34, 0.90, 0.66))
		draw_rect(Rect2(jdx - 4.0, ground_y - 17.0 + bob, 4.0, 4.0), Color(0.82, 1.0, 0.92))
		_draw_nameplate(jdx, ground_y - 34.0, "옥!", Color(0.60, 1.0, 0.80))

	for fx2 in drop_fx_list:
		var age2 := float(fx2["age"])
		var fy := ground_y - 60.0 + age2 * 82.0
		_draw_yeopjeon(Vector2(float(fx2["x"]), minf(ground_y - 10.0, fy)), 9.0)

	if royal_seal_dropped:
		draw_circle(Vector2(royal_seal_x, ground_y - 12.0), 22.0, Color(1.0, 0.90, 0.30, 0.16))
		draw_rect(Rect2(royal_seal_x - 10.0, ground_y - 20.0, 20.0, 20.0), Color(0.98, 0.88, 0.20))
		draw_rect(Rect2(royal_seal_x - 4.0, ground_y - 14.0, 8.0, 8.0), Color(0.80, 0.28, 0.22))
		_draw_nameplate(royal_seal_x, ground_y - 26.0, "어보!", Color(1.0, 0.96, 0.45))

	# 3r. General AI (장군: 캐릭터 시트 v1 스프라이트 — 로드 실패 시 _draw_general_code 폴백)
	if general_present:
		_draw_general_sheet()
		_draw_general_encounter_fx()
	else:
		_draw_general_join_site()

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
		elif str(fx["kind"]) == "thrust":
			# Sprint 26 (21번): 창 찌르기 궤적 — x1(무관)→x2(대상) 방향으로 짧게 뻗었다 사라짐
			var tx1 := lerpf(float(fx["x1"]), float(fx["x2"]), clampf(0.25 + f_prog * 0.55, 0.0, 1.0))
			var ty := ground_y - 30.0
			var alp := 1.0 - f_prog
			draw_line(Vector2(tx1, ty), Vector2(lerpf(tx1, float(fx["x2"]), 0.35), ty), Color(1.0, 0.96, 0.86, alp), 3.0)
			draw_line(Vector2(tx1, ty - 3.0), Vector2(lerpf(tx1, float(fx["x2"]), 0.30), ty - 3.0), Color(0.92, 0.94, 0.98, alp * 0.8), 1.5)

	# 3s2. Sprint 13: 밤 횃불 조명 (flicker + glow halo + 지면 반사)
	_draw_torches()
	# 3t. Crown Prince on mount (세자, 기마 자세)
	_draw_mount_passives()
	_draw_prince_torch_light()
	_draw_crown_prince_and_mount()
	# Sprint 19: 영수 등장 이벤트(솟아오름·하늘 강림)는 세자 앞에 그려 확실히 보이게 한다
	_draw_mount_appearances()
	# 3t1. Sprint 14: 삽살개 동반자 · 후퇴선 안내 · 해질녘 귀환 화살표
	_draw_sapsal_companion()
	_draw_retreat_guide()
	_draw_dusk_return_indicator()

	# 3t2. Sprint 13: 밤 대기 연출 (반딧불·안개)
	_draw_night_atmosphere()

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

	# 3w2. Sprint 14: 야생 새·나비·반딧불 (생동감)
	_draw_ambient_life(season_idx, winter, blood_moon_eve, cam_x)

	# ---------------- 4. Sprint 13: 전경 수면 · 배 · 수면 반사 · 비 · 파문 ----------------
	_draw_water_base(sky_top, sky_bot, winter)
	_draw_shipyard_ship()
	_draw_water_reflections()
	_draw_fish_jumps()
	_draw_rain()
	_draw_sailing_anim()
	# Sprint 30 (31번): 느리게 흐르는 안개 + 전경 갈대 실루엣(바람에 흔들림) — 깊이감과 잔잔한 생동감
	_draw_drifting_fog(cam_x)
	# Sprint 31 (39번): 환경 애니메이션 — 떠다니는 빛 입자 · 바람결 · 모닥불 불티/연기
	_draw_s31_environment_fx(season_idx, winter, cam_x, view_l, view_w)
	_draw_foreground_reeds(season_idx, winter, cam_x)
	# Sprint 22: 화면 가장자리 어보 방향 표시 · 직업 상실 플로팅 텍스트
	_draw_night_pool_indicator()
	_draw_drop_gesture()
	_draw_seal_alert(cam_x)
	_draw_float_texts()
	# Sprint 24: 인트로 연출 (게임 시작 시 활잡이→세자→보부상→본진)
	if intro_active:
		# Sprint 36A-fix: 인트로 전용 이름표가 월드 이름표 예산/충돌 목록에 막히지 않도록 장면 그리기 전에 초기화
		_play_nameplate_count = 0
		read_frame_nameplates = []
		read_frame_nameplate_rects = []
		read_frame_np_flat = PackedFloat32Array()
		_draw_intro_scene()
	# Sprint 34A: 섬 이동/자산 준비 중 검은 화면 대신 짧은 진행률 표시
	_draw_bg_load_overlay(cam_x)
	if _char_tf_on:
		read_frame_stats["tf_leaked"] = 1
		_char_tf_end()


func _intro_sprite_archer(ix: float, gy: float, facing: float, with_seal: bool, s: float = 1.0) -> void:
	draw_rect(Rect2(ix - 12.0 * s, gy - 4.0, 24.0 * s, 4.0), Color(0.05, 0.05, 0.05, 0.35))
	draw_rect(Rect2(ix - 8.0 * s, gy - 34.0 * s, 16.0 * s, 26.0 * s), Color(0.24, 0.40, 0.28))
	draw_rect(Rect2(ix - 8.0 * s, gy - 34.0 * s, 5.0 * s, 26.0 * s), Color(0.16, 0.28, 0.20))
	draw_rect(Rect2(ix - 7.0 * s, gy - 46.0 * s, 14.0 * s, 12.0 * s), Color(0.95, 0.82, 0.68))
	draw_rect(Rect2(ix - 9.0 * s, gy - 50.0 * s, 18.0 * s, 6.0 * s), Color(0.18, 0.16, 0.14))
	draw_rect(Rect2(ix - 11.0 * s, gy - 46.0 * s, 24.0 * s, 3.0 * s), Color(0.18, 0.16, 0.14))
	draw_rect(Rect2(ix - 6.0 * s, gy - 8.0 * s, 5.0 * s, 8.0 * s), Color(0.10, 0.08, 0.08))
	draw_rect(Rect2(ix + 2.0 * s, gy - 8.0 * s, 5.0 * s, 8.0 * s), Color(0.10, 0.08, 0.08))
	# 활
	var bx := ix + facing * 14.0 * s
	draw_arc(Vector2(bx, gy - 26.0 * s), 16.0 * s, -PI * 0.45, PI * 0.45, 10, Color(0.60, 0.44, 0.24), 2.4 * s)
	draw_line(Vector2(bx + facing * 3.0 * s, gy - 40.0 * s), Vector2(bx + facing * 3.0 * s, gy - 12.0 * s), Color(0.88, 0.86, 0.76), 1.2 * s)
	if with_seal:
		var sx := ix - facing * 12.0 * s
		draw_circle(Vector2(sx, gy - 30.0 * s), 14.0 * s, Color(1.0, 0.88, 0.32, 0.20))
		draw_rect(Rect2(sx - 7.0 * s, gy - 38.0 * s, 14.0 * s, 14.0 * s), Color(1.0, 0.90, 0.30))
		draw_rect(Rect2(sx - 3.0 * s, gy - 34.0 * s, 6.0 * s, 6.0 * s), Color(0.82, 0.28, 0.22))


func _intro_sprite_prince(ix: float, gy: float, s: float = 1.0) -> void:
	draw_rect(Rect2(ix - 14.0 * s, gy - 4.0, 28.0 * s, 4.0), Color(0.05, 0.05, 0.05, 0.35))
	draw_colored_polygon(PackedVector2Array([Vector2(ix - 4.0 * s, gy - 36.0 * s), Vector2(ix - 20.0 * s, gy - 18.0 * s), Vector2(ix - 15.0 * s, gy), Vector2(ix - 2.0 * s, gy - 14.0 * s)]), Color(0.08, 0.12, 0.28))
	draw_rect(Rect2(ix - 11.0 * s, gy - 36.0 * s, 22.0 * s, 30.0 * s), Color(0.16, 0.28, 0.56))
	draw_rect(Rect2(ix - 11.0 * s, gy - 36.0 * s, 5.0 * s, 30.0 * s), Color(0.10, 0.18, 0.40))
	draw_rect(Rect2(ix + 3.0 * s, gy - 34.0 * s, 5.0 * s, 24.0 * s), Color(0.30, 0.46, 0.76))
	draw_circle(Vector2(ix + 2.0 * s, gy - 22.0 * s), 4.5 * s, Color(0.95, 0.80, 0.36))
	draw_circle(Vector2(ix + 2.0 * s, gy - 22.0 * s), 2.4 * s, Color(0.20, 0.40, 0.70))
	draw_rect(Rect2(ix - 11.0 * s, gy - 10.0 * s, 22.0 * s, 3.0 * s), Color(0.70, 0.86, 0.78))
	draw_rect(Rect2(ix - 6.0 * s, gy - 48.0 * s, 13.0 * s, 12.0 * s), Color(0.95, 0.82, 0.68))
	draw_rect(Rect2(ix - 7.0 * s, gy - 56.0 * s, 15.0 * s, 8.0 * s), Color(0.10, 0.12, 0.22))
	draw_colored_polygon(PackedVector2Array([Vector2(ix - 6.0 * s, gy - 52.0 * s), Vector2(ix - 14.0 * s, gy - 64.0 * s), Vector2(ix - 3.0 * s, gy - 54.0 * s)]), Color(0.16, 0.18, 0.30))
	draw_colored_polygon(PackedVector2Array([Vector2(ix - 1.0 * s, gy - 53.0 * s), Vector2(ix - 9.0 * s, gy - 66.0 * s), Vector2(ix + 1.0 * s, gy - 55.0 * s)]), Color(0.16, 0.18, 0.30))
	draw_rect(Rect2(ix - 5.0 * s, gy - 54.0 * s, 11.0 * s, 2.0 * s), Color(0.95, 0.80, 0.36))
	draw_rect(Rect2(ix - 6.0 * s, gy - 46.0 * s, 4.0 * s, 10.0 * s), Color(0.82, 0.68, 0.56))


func _intro_sprite_peddler(ix: float, gy: float) -> void:
	draw_rect(Rect2(ix - 16.0, gy - 4.0, 44.0, 4.0), Color(0.05, 0.05, 0.05, 0.35))
	draw_rect(Rect2(ix - 12.0, gy - 38.0, 22.0, 30.0), Color(0.54, 0.30, 0.60))
	draw_rect(Rect2(ix - 8.0, gy - 49.0, 14.0, 12.0), Color(0.96, 0.82, 0.68))
	draw_rect(Rect2(ix - 15.0, gy - 56.0, 28.0, 8.0), Color(0.18, 0.18, 0.22))
	draw_rect(Rect2(ix - 15.0, gy - 56.0, 28.0, 3.0), Color(0.30, 0.30, 0.36))
	draw_rect(Rect2(ix - 34.0, gy - 42.0, 22.0, 28.0), Color(0.96, 0.78, 0.24))
	draw_rect(Rect2(ix - 34.0, gy - 42.0, 7.0, 28.0), Color(0.78, 0.60, 0.16))
	draw_rect(Rect2(ix - 30.0, gy - 50.0, 14.0, 8.0), Color(0.86, 0.68, 0.20))
	draw_line(Vector2(ix + 16.0, gy - 46.0), Vector2(ix + 18.0, gy), Color(0.50, 0.36, 0.20), 3.0)


func _intro_grad(view_l: float, view_top: float, view_w: float, view_h: float, gy: float, c_top: Color, c_bot: Color, bands: int = 30) -> void:
	# Sprint 32 (40번): 월페이퍼식 정지 일러스트 공통 — 화면 전체(커버 범위)를 불투명 그라데이션으로 채운다
	var sky_h := maxf(1.0, gy - view_top)
	var n_b := maxi(2, bands)
	for b in range(n_b):
		var ft := float(b) / float(n_b - 1)
		var y0 := view_top + sky_h * float(b) / float(n_b)
		var y1 := view_top + sky_h * float(b + 1) / float(n_b)
		draw_rect(Rect2(view_l, y0, view_w, y1 - y0 + 2.0), c_top.lerp(c_bot, ft))
	draw_rect(Rect2(view_l, gy, view_w, maxf(2.0, view_top + view_h - gy)), c_bot.darkened(0.30))


func _intro_water_front(view_l: float, view_w: float, gy: float, t: float, glow_x: float, glow_col: Color, glow_x2: float = -99999.0, glow2: Color = Color(1.0, 0.82, 0.42), base_col: Color = TOKEN_NIGHT_BOT.lerp(TOKEN_NIGHT_TOP, 0.35)) -> void:
	# Sprint 36A: 월페이퍼 전경 수면 — 지면선 아래(패널 위·좌우 여백에 보이는 물가)에 등불·불빛·달빛이 수직으로 흔들리며 반사된다
	var wy := gy + 4.0
	var bottom := 760.0
	var wh := maxf(8.0, bottom - wy)
	draw_rect(Rect2(view_l, wy, view_w, wh), base_col)
	draw_rect(Rect2(view_l, wy, view_w, 1.5), Color(0.58, 0.70, 0.86, 0.28))
	for i in range(12):
		var ry := wy + 7.0 + float(i) * 15.0
		if ry > bottom - 4.0:
			break
		var rw := 46.0 + float((i * 29) % 44)
		var rx := view_l + fmod(float(i * 233) + t * (10.0 + float(i % 3) * 5.0), maxf(1.0, view_w))
		draw_rect(Rect2(rx, ry, rw, 2.0), Color(0.70, 0.82, 0.96, 0.13))
	for k in range(2):
		var gx := glow_x if k == 0 else glow_x2
		if gx < view_l - 40.0 or gx > view_l + view_w + 40.0:
			continue
		var gc: Color = glow_col if k == 0 else glow2
		for si in range(9):
			var sy := wy + 6.0 + float(si) * 13.0
			if sy > bottom - 3.0:
				break
			var sw := (30.0 - float(si) * 2.8) * (0.82 + 0.18 * sin(t * 2.6 + float(si) * 0.9))
			if sw <= 3.0:
				continue
			var sx := gx + sin(t * 1.7 + float(si) * 1.1) * 4.0
			draw_rect(Rect2(sx - sw * 0.5, sy, sw, 3.0), Color(gc.r, gc.g, gc.b, 0.46 - float(si) * 0.042))


func _intro_water_streaks(cx: float, y_top: float, y_bot: float, t: float, col: Color, rows: int = 6, start_w: float = 26.0) -> void:
	# Sprint 36A: 이미 그려진 물(바다) 위에 불빛·달빛 수직 반사 줄기
	for i in range(rows):
		var ry := y_top + float(i) * maxf(4.0, (y_bot - y_top) / float(maxi(1, rows)))
		var sw := start_w - float(i) * (start_w * 0.11)
		if sw <= 3.0:
			continue
		draw_rect(Rect2(cx - sw * 0.5 + sin(t * 1.8 + float(i)) * 3.0, ry, sw, 2.5), Color(col.r, col.g, col.b, maxf(0.06, 0.36 - float(i) * 0.045)))


func _intro_seal_icon(cx: float, cy: float, s: float = 1.0, glow_a: float = 1.0) -> void:
	# Sprint 32 (40번): 어보(御寶) 아이콘 — 금빛 보새(보물) + 붉은 인주 + 금빛 발광. 인트로 전체에서 '어보'로 통일
	draw_circle(Vector2(cx, cy), 24.0 * s, Color(1.0, 0.88, 0.32, 0.20 * glow_a))
	draw_circle(Vector2(cx, cy), 14.0 * s, Color(1.0, 0.90, 0.36, 0.30 * glow_a))
	draw_rect(Rect2(cx - 8.0 * s, cy - 8.0 * s, 16.0 * s, 16.0 * s), Color(1.0, 0.90, 0.30))
	draw_rect(Rect2(cx - 8.0 * s, cy - 8.0 * s, 16.0 * s, 3.0 * s), Color(1.0, 0.96, 0.62))
	draw_rect(Rect2(cx - 8.0 * s, cy - 8.0 * s, 3.0 * s, 16.0 * s), Color(1.0, 0.96, 0.62))
	draw_rect(Rect2(cx - 3.5 * s, cy - 3.5 * s, 7.0 * s, 7.0 * s), Color(0.82, 0.28, 0.22))


func _intro_sprite_child_prince(ix: float, gy: float, s: float = 0.78, face: float = 1.0) -> void:
	# 어린 세자 — 쪽빛 도포 자락 + 작은 금빛 왕관
	draw_rect(Rect2(ix - 13.0 * s, gy - 4.0, 26.0 * s, 4.0), Color(0.05, 0.05, 0.05, 0.30))
	draw_colored_polygon(PackedVector2Array([Vector2(ix - face * 4.0 * s, gy - 34.0 * s), Vector2(ix - face * 19.0 * s, gy - 13.0 * s), Vector2(ix - face * 13.0 * s, gy), Vector2(ix - face * 2.0 * s, gy - 12.0 * s)]), Color(0.08, 0.12, 0.28))
	draw_rect(Rect2(ix - 10.0 * s, gy - 34.0 * s, 20.0 * s, 30.0 * s), Color(0.16, 0.28, 0.56))
	draw_rect(Rect2(ix - 10.0 * s, gy - 34.0 * s, 5.0 * s, 30.0 * s), Color(0.10, 0.18, 0.40))
	draw_rect(Rect2(ix + 3.0 * s, gy - 32.0 * s, 5.0 * s, 26.0 * s), Color(0.30, 0.46, 0.76))
	draw_rect(Rect2(ix - 10.0 * s, gy - 11.0 * s, 20.0 * s, 3.0 * s), Color(0.72, 0.86, 0.78))
	draw_circle(Vector2(ix + face * 2.0 * s, gy - 22.0 * s), 3.6 * s, Color(0.95, 0.80, 0.36))
	draw_rect(Rect2(ix - 6.0 * s, gy - 45.0 * s, 12.0 * s, 12.0 * s), Color(0.96, 0.84, 0.70))
	draw_rect(Rect2(ix - 6.0 * s, gy - 45.0 * s, 4.0 * s, 12.0 * s), Color(0.82, 0.68, 0.56))
	draw_rect(Rect2(ix + face * 2.0 * s - 1.5 * s, gy - 40.0 * s, 3.0 * s, 3.0 * s), Color(0.14, 0.12, 0.12))
	# 금빛 어린 왕관
	draw_circle(Vector2(ix, gy - 51.0 * s), 15.0 * s, Color(1.0, 0.86, 0.36, 0.22))
	draw_colored_polygon(PackedVector2Array([Vector2(ix - 8.0 * s, gy - 45.0 * s), Vector2(ix - 8.0 * s, gy - 53.0 * s), Vector2(ix - 4.0 * s, gy - 49.0 * s), Vector2(ix, gy - 56.0 * s), Vector2(ix + 4.0 * s, gy - 49.0 * s), Vector2(ix + 8.0 * s, gy - 53.0 * s), Vector2(ix + 8.0 * s, gy - 45.0 * s)]), Color(1.0, 0.86, 0.34))
	draw_rect(Rect2(ix - 8.0 * s, gy - 47.5 * s, 16.0 * s, 2.5 * s), Color(1.0, 0.96, 0.62))
	draw_circle(Vector2(ix, gy - 48.0 * s), 1.8 * s, Color(0.86, 0.24, 0.20))


func _intro_sprite_king(ix: float, gy: float, s: float = 1.0, face: float = 1.0) -> void:
	# 아버지 왕 — 진홍 곤룡포 + 금빛 왕관 + 흰 수염
	draw_rect(Rect2(ix - 16.0 * s, gy - 4.0, 32.0 * s, 4.0), Color(0.05, 0.05, 0.05, 0.30))
	draw_colored_polygon(PackedVector2Array([Vector2(ix - face * 4.0 * s, gy - 38.0 * s), Vector2(ix - face * 22.0 * s, gy - 14.0 * s), Vector2(ix - face * 15.0 * s, gy), Vector2(ix - face * 2.0 * s, gy - 14.0 * s)]), Color(0.30, 0.08, 0.10))
	draw_rect(Rect2(ix - 12.0 * s, gy - 38.0 * s, 24.0 * s, 34.0 * s), Color(0.60, 0.18, 0.18))
	draw_rect(Rect2(ix - 12.0 * s, gy - 38.0 * s, 6.0 * s, 34.0 * s), Color(0.42, 0.10, 0.12))
	draw_rect(Rect2(ix + 4.0 * s, gy - 36.0 * s, 6.0 * s, 30.0 * s), Color(0.76, 0.26, 0.22))
	draw_circle(Vector2(ix + face * 2.0 * s, gy - 23.0 * s), 5.0 * s, Color(0.95, 0.80, 0.36))
	draw_circle(Vector2(ix + face * 2.0 * s, gy - 23.0 * s), 2.8 * s, Color(0.84, 0.62, 0.22))
	draw_rect(Rect2(ix - 12.0 * s, gy - 12.0 * s, 24.0 * s, 3.5 * s), Color(0.94, 0.80, 0.36))
	# 얼굴 + 흰 수염
	draw_rect(Rect2(ix - 7.0 * s, gy - 50.0 * s, 14.0 * s, 13.0 * s), Color(0.96, 0.84, 0.70))
	draw_rect(Rect2(ix - 7.0 * s, gy - 50.0 * s, 4.0 * s, 13.0 * s), Color(0.82, 0.68, 0.56))
	draw_rect(Rect2(ix + face * 2.0 * s - 1.5 * s, gy - 45.0 * s, 3.0 * s, 3.0 * s), Color(0.14, 0.12, 0.12))
	draw_colored_polygon(PackedVector2Array([Vector2(ix - 5.0 * s, gy - 40.0 * s), Vector2(ix, gy - 33.0 * s), Vector2(ix + 5.0 * s, gy - 40.0 * s)]), Color(0.92, 0.92, 0.90))
	# 금빛 왕관 (익선관 + 관모)
	draw_circle(Vector2(ix, gy - 57.0 * s), 20.0 * s, Color(1.0, 0.86, 0.36, 0.24))
	draw_rect(Rect2(ix - 9.0 * s, gy - 56.0 * s, 18.0 * s, 7.0 * s), Color(1.0, 0.84, 0.30))
	draw_rect(Rect2(ix - 9.0 * s, gy - 56.0 * s, 18.0 * s, 2.0 * s), Color(1.0, 0.96, 0.64))
	draw_colored_polygon(PackedVector2Array([Vector2(ix - 6.0 * s, gy - 54.0 * s), Vector2(ix, gy - 64.0 * s), Vector2(ix + 6.0 * s, gy - 54.0 * s)]), Color(0.98, 0.78, 0.24))
	draw_circle(Vector2(ix, gy - 55.0 * s), 2.2 * s, Color(0.84, 0.26, 0.20))


func _intro_sprite_general(ix: float, gy: float, s: float = 1.0, face: float = 1.0, t: float = 0.0) -> void:
	# 장군 — 투구(붉은 술)·청록 갑옷·금빛 허리띠·청록 깃발
	var sway := sin(t * 4.0) * 2.5
	draw_rect(Rect2(ix - 14.0 * s, gy - 4.0, 28.0 * s, 4.0), Color(0.05, 0.05, 0.05, 0.32))
	# 깃발 (등 뒤)
	draw_rect(Rect2(ix - face * 14.0 * s, gy - 78.0 * s, 3.0 * s, 76.0 * s), Color(0.84, 0.76, 0.56))
	draw_colored_polygon(PackedVector2Array([Vector2(ix - face * 14.0 * s, gy - 78.0 * s), Vector2(ix - face * 40.0 * s, gy - 72.0 * s + sway), Vector2(ix - face * 34.0 * s, gy - 62.0 * s + sway * 0.6), Vector2(ix - face * 14.0 * s, gy - 58.0 * s)]), Color(0.16, 0.62, 0.66, 0.96))
	draw_rect(Rect2(ix - face * 38.0 * s if face > 0.0 else ix + 14.0 * s, gy - 78.0 * s, 24.0 * s, 2.0 * s), Color(0.96, 0.82, 0.38, 0.95))
	# 갑옷 몸통
	draw_colored_polygon(PackedVector2Array([Vector2(ix - face * 4.0 * s, gy - 40.0 * s), Vector2(ix - face * 18.0 * s, gy - 14.0 * s), Vector2(ix - face * 12.0 * s, gy), Vector2(ix - face * 2.0 * s, gy - 14.0 * s)]), Color(0.09, 0.34, 0.40))
	draw_rect(Rect2(ix - 12.0 * s, gy - 40.0 * s, 24.0 * s, 36.0 * s), Color(0.16, 0.54, 0.62))
	draw_rect(Rect2(ix - 12.0 * s, gy - 40.0 * s, 6.0 * s, 36.0 * s), Color(0.10, 0.38, 0.46))
	draw_rect(Rect2(ix + 4.0 * s, gy - 38.0 * s, 6.0 * s, 32.0 * s), Color(0.24, 0.66, 0.72))
	draw_rect(Rect2(ix - 12.0 * s, gy - 16.0 * s, 24.0 * s, 3.5 * s), Color(0.94, 0.78, 0.34))
	draw_circle(Vector2(ix + face * 2.0 * s, gy - 28.0 * s), 4.2 * s, Color(0.94, 0.78, 0.34))
	draw_circle(Vector2(ix + face * 2.0 * s, gy - 28.0 * s), 2.2 * s, Color(0.20, 0.50, 0.58))
	# 얼굴 + 투구
	draw_rect(Rect2(ix - 7.0 * s, gy - 53.0 * s, 14.0 * s, 13.0 * s), Color(0.95, 0.82, 0.68))
	draw_rect(Rect2(ix + face * 2.0 * s - 1.5 * s, gy - 47.0 * s, 3.0 * s, 3.0 * s), Color(0.14, 0.12, 0.12))
	draw_rect(Rect2(ix - 9.0 * s, gy - 62.0 * s, 18.0 * s, 10.0 * s), Color(0.14, 0.28, 0.36))
	draw_rect(Rect2(ix - 9.0 * s, gy - 62.0 * s, 18.0 * s, 2.5 * s), Color(0.24, 0.42, 0.50))
	draw_colored_polygon(PackedVector2Array([Vector2(ix - 2.0 * s, gy - 62.0 * s), Vector2(ix + sway * 0.4, gy - 76.0 * s), Vector2(ix + 2.0 * s, gy - 62.0 * s)]), Color(0.95, 0.32, 0.26))
	draw_rect(Rect2(ix - 11.0 * s, gy - 55.0 * s, 22.0 * s, 2.0 * s), Color(0.94, 0.78, 0.34))


func _intro_dokkaebi_sil(ix: float, gy: float, s: float = 1.0, alpha: float = 1.0, t: float = 0.0, face: float = 1.0) -> void:
	# 도깨비 실루엣 — 뿔·방망이·보랏빛 눈 (월페이퍼 톤)
	var body := Color(0.15, 0.09, 0.20, alpha)
	var body_d := Color(0.09, 0.05, 0.13, alpha)
	var sway := sin(t * 3.0 + ix * 0.01) * 2.0 * s
	var wob := absf(sin(t * 5.0 + ix * 0.02)) * 2.0 * s
	draw_rect(Rect2(ix - 12.0 * s, gy - 3.0, 24.0 * s, 3.0), Color(0.04, 0.03, 0.05, 0.30 * alpha))
	draw_rect(Rect2(ix - 11.0 * s + sway, gy - 38.0 * s - wob, 22.0 * s, 38.0 * s), body)
	draw_rect(Rect2(ix - 11.0 * s + sway, gy - 38.0 * s - wob, 6.0 * s, 38.0 * s), body_d)
	draw_rect(Rect2(ix - 8.0 * s + sway, gy - 5.0, 5.0 * s, 5.0), body_d)
	draw_rect(Rect2(ix + 3.0 * s + sway, gy - 5.0, 5.0 * s, 5.0), body_d)
	# 뿔
	draw_colored_polygon(PackedVector2Array([Vector2(ix - 9.0 * s + sway, gy - 38.0 * s - wob), Vector2(ix - 13.0 * s + sway, gy - 50.0 * s - wob), Vector2(ix - 4.0 * s + sway, gy - 38.0 * s - wob)]), Color(0.82, 0.78, 0.86, alpha))
	draw_colored_polygon(PackedVector2Array([Vector2(ix + 4.0 * s + sway, gy - 38.0 * s - wob), Vector2(ix + 13.0 * s + sway, gy - 50.0 * s - wob), Vector2(ix + 9.0 * s + sway, gy - 38.0 * s - wob)]), Color(0.82, 0.78, 0.86, alpha))
	# 방망이
	draw_rect(Rect2(ix + face * (11.0 * s + sway), gy - 32.0 * s - wob, 6.0 * s, 26.0 * s), Color(0.26, 0.18, 0.14, alpha))
	draw_rect(Rect2(ix + face * (11.0 * s + sway), gy - 34.0 * s - wob, 8.0 * s, 6.0 * s), Color(0.36, 0.26, 0.20, alpha))
	# 보랏빛 눈 (발광)
	var eye_y := gy - 30.0 * s - wob
	var eg := 0.75 + 0.25 * sin(t * 4.0 + ix)
	draw_circle(Vector2(ix - 4.0 * s + sway, eye_y), 6.0 * s, Color(0.62, 0.32, 0.94, 0.30 * alpha * eg))
	draw_circle(Vector2(ix + 4.0 * s + sway, eye_y), 6.0 * s, Color(0.62, 0.32, 0.94, 0.30 * alpha * eg))
	draw_rect(Rect2(ix - 6.0 * s + sway, eye_y - 1.5 * s, 4.0 * s, 3.0 * s), Color(0.82, 0.56, 1.0, alpha))
	draw_rect(Rect2(ix + 2.0 * s + sway, eye_y - 1.5 * s, 4.0 * s, 3.0 * s), Color(0.82, 0.56, 1.0, alpha))


func _intro_palace(bx: float, gy: float, s: float = 1.0, burning: bool = false, t: float = 0.0, lit: bool = true) -> void:
	# 월페이퍼 톤 한옥 궁궐 — 돌 기단·진홍 기둥·기와 지붕·금빛 치미
	var floor_y := gy
	draw_rect(Rect2(bx - 150.0 * s, floor_y - 12.0 * s, 300.0 * s, 12.0 * s), Color(0.44, 0.42, 0.40))
	draw_rect(Rect2(bx - 150.0 * s, floor_y - 12.0 * s, 300.0 * s, 2.5 * s), Color(0.58, 0.56, 0.52))
	# 벽면
	draw_rect(Rect2(bx - 116.0 * s, floor_y - 96.0 * s, 232.0 * s, 84.0 * s), Color(0.20, 0.20, 0.24))
	# 기둥
	for i in range(5):
		var px := bx - 108.0 * s + float(i) * 54.0 * s
		draw_rect(Rect2(px - 4.0 * s, floor_y - 96.0 * s, 8.0 * s, 84.0 * s), Color(0.62, 0.20, 0.18))
	# 창호 (불 켜진 창)
	if lit:
		var wc := Color(TOKEN_GOLD.r, TOKEN_GOLD.g, TOKEN_GOLD.b, 0.95) if not burning else Color(TOKEN_HANJI_BOT.r, TOKEN_HANJI_BOT.g, TOKEN_HANJI_BOT.b, 0.88)
		draw_rect(Rect2(bx - 98.0 * s, floor_y - 78.0 * s, 34.0 * s, 34.0 * s), wc)
		draw_rect(Rect2(bx + 64.0 * s, floor_y - 78.0 * s, 34.0 * s, 34.0 * s), wc)
		draw_rect(Rect2(bx - 6.0 * s, floor_y - 66.0 * s, 30.0 * s, 44.0 * s), Color(0.34, 0.18, 0.14))
	# 지붕 (처마가 위로 들린 2단)
	draw_colored_polygon(PackedVector2Array([Vector2(bx - 172.0 * s, floor_y - 96.0 * s), Vector2(bx - 140.0 * s, floor_y - 124.0 * s), Vector2(bx + 140.0 * s, floor_y - 124.0 * s), Vector2(bx + 172.0 * s, floor_y - 96.0 * s)]), Color(0.14, 0.16, 0.22))
	draw_colored_polygon(PackedVector2Array([Vector2(bx - 132.0 * s, floor_y - 124.0 * s), Vector2(bx - 96.0 * s, floor_y - 148.0 * s), Vector2(bx + 96.0 * s, floor_y - 148.0 * s), Vector2(bx + 132.0 * s, floor_y - 124.0 * s)]), Color(0.17, 0.19, 0.26))
	draw_rect(Rect2(bx - 100.0 * s, floor_y - 154.0 * s, 200.0 * s, 7.0 * s), Color(0.12, 0.14, 0.20))
	# 금빛 용마루 끝 장식
	draw_rect(Rect2(bx - 106.0 * s, floor_y - 156.0 * s, 8.0 * s, 7.0 * s), TOKEN_GOLD)
	draw_rect(Rect2(bx + 98.0 * s, floor_y - 156.0 * s, 8.0 * s, 7.0 * s), TOKEN_GOLD)
	# Sprint 36A (v4): 단청 오방색은 본진 누각·장군 깃발·세자 의복에만 — 인트로 궁궐은 먹빛 처마 띠 + 금빛 선으로 절제
	draw_rect(Rect2(bx - 116.0 * s, floor_y - 100.0 * s, 232.0 * s, 5.0 * s), Color(0.13, 0.11, 0.14, 0.95))
	draw_rect(Rect2(bx - 176.0 * s, floor_y - 100.0 * s, 352.0 * s, 2.0 * s), Color(TOKEN_GOLD.r, TOKEN_GOLD.g, TOKEN_GOLD.b, 0.92))
	# Sprint 36A: 등불 금빛 — 처마 아래 매다는 등불 3개(점등 시 잔잔히 흔들림)
	if lit or burning:
		var lantern_col := TOKEN_GOLD if lit else TOKEN_HANJI_BOT
		for li in range(3):
			var lx2 := bx + (float(li) - 1.0) * 84.0 * s
			var ly2 := floor_y - 86.0 * s
			var lg := 0.75 + 0.25 * sin(t * 3.0 + float(li) * 1.7)
			draw_circle(Vector2(lx2, ly2), 12.0 * s, Color(lantern_col.r, lantern_col.g, lantern_col.b, 0.16 * lg))
			draw_rect(Rect2(lx2 - 3.0 * s, ly2 - 5.0 * s, 6.0 * s, 9.0 * s), Color(TOKEN_GOLD.r, TOKEN_GOLD.g, TOKEN_GOLD.b, 0.95 * lg))
			draw_rect(Rect2(lx2 - 1.5 * s, ly2 - 3.5 * s, 3.0 * s, 4.0 * s), TOKEN_GOLD.lerp(Color(1.0, 0.98, 0.92), 0.55))
	if burning:
		# 벽 안쪽에서 새어 나오는 화광
		draw_rect(Rect2(bx - 112.0 * s, floor_y - 92.0 * s, 224.0 * s, 78.0 * s), Color(TOKEN_HANJI_BOT.r, TOKEN_HANJI_BOT.g, TOKEN_HANJI_BOT.b, 0.16 + 0.05 * sin(t * 6.0)))
		for i in range(5):
			var fx := bx - 110.0 * s + float(i) * 54.0 * s
			var fh := (26.0 + 16.0 * sin(t * 6.0 + float(i) * 1.3)) * s
			draw_colored_polygon(PackedVector2Array([Vector2(fx - 12.0 * s, floor_y - 120.0 * s), Vector2(fx + sin(t * 5.0 + float(i)) * 5.0, floor_y - 120.0 * s - fh), Vector2(fx + 12.0 * s, floor_y - 120.0 * s)]), Color(TOKEN_HANJI_BOT.r, TOKEN_HANJI_BOT.g, TOKEN_HANJI_BOT.b, 0.88))
			draw_colored_polygon(PackedVector2Array([Vector2(fx - 5.0 * s, floor_y - 120.0 * s), Vector2(fx, floor_y - 120.0 * s - fh * 0.55), Vector2(fx + 5.0 * s, floor_y - 120.0 * s)]), Color(TOKEN_GOLD.r, TOKEN_GOLD.g, TOKEN_GOLD.b, 0.92))


func _intro_pines(view_l: float, view_w: float, base_y: float, col: Color, step: float = 86.0, seed_i: int = 0) -> void:
	var n := int(view_w / step) + 3
	for i in range(n):
		var px := view_l + float(i) * step
		var hh := 34.0 + float((i * 13 + seed_i * 7) % 22)
		draw_rect(Rect2(px - 2.0, base_y - hh * 0.5, 4.0, hh * 0.5), col.darkened(0.25))
		draw_colored_polygon(PackedVector2Array([Vector2(px - 14.0, base_y - hh * 0.42), Vector2(px, base_y - hh), Vector2(px + 14.0, base_y - hh * 0.42)]), col)
		draw_colored_polygon(PackedVector2Array([Vector2(px - 11.0, base_y - hh * 0.68), Vector2(px, base_y - hh * 1.15), Vector2(px + 11.0, base_y - hh * 0.68)]), col)


# =========================================================
# Sprint 36A-fix: 월페이퍼 밀도 보강 공용 헬퍼 (구름·산등성이·안개·별·새·불길·연기·불티·나무)
# =========================================================
func _intro_stars(view_l: float, view_w: float, t: float, count: int, col: Color, seed_i: int = 0) -> void:
	for i in range(count):
		var sx := view_l + fmod(float(i * 197 + seed_i * 53), maxf(1.0, view_w))
		var sy := 18.0 + float((i * 73 + seed_i * 17) % 300)
		var tw := 0.55 + 0.45 * sin(t * 1.6 + float(i) * 0.7)
		var sz := 2.0 if i % 5 == 0 else 1.5
		draw_rect(Rect2(sx, sy, sz, sz), Color(col.r, col.g, col.b, col.a * tw))
		if i % 9 == 0:
			draw_rect(Rect2(sx - 3.0, sy + 0.5, 8.0, 1.0), Color(col.r, col.g, col.b, col.a * tw * 0.5))
			draw_rect(Rect2(sx + 0.5, sy - 3.0, 1.0, 8.0), Color(col.r, col.g, col.b, col.a * tw * 0.5))


func _intro_cloud_band(cam_x: float, y: float, t: float, col: Color, count: int, speed: float, w_scale: float, h: float, seed_i: int = 0) -> void:
	var span := 2000.0
	for i in range(count):
		var w := (180.0 + float((i * 89 + seed_i * 31) % 190)) * w_scale
		var cx := cam_x - 1000.0 + fmod(float(i) * (span / float(maxi(1, count))) + t * speed + float(seed_i) * 113.0, span)
		var cy := y + float((i * 37 + seed_i * 19) % 44)
		draw_rect(Rect2(cx, cy, w, h), col)
		draw_rect(Rect2(cx + w * 0.12, cy - h * 0.55, w * 0.52, h * 0.65), col)
		draw_rect(Rect2(cx + w * 0.42, cy - h * 0.98, w * 0.34, h * 0.75), col)
		draw_rect(Rect2(cx + w * 0.20, cy + h * 0.72, w * 0.62, h * 0.38), Color(col.r, col.g, col.b, col.a * 0.55))


func _intro_ridge(cam_x: float, base_y: float, height: float, col: Color, parallax: float, span: float, seed_i: int = 0) -> void:
	# Sprint 36A-fix: x 단조 증가 능선 폴리곤(삼각분할 실패 없음) — 봉우리와 골짜기를 뚜렷하게
	var off := fmod(cam_x * parallax, span)
	var x_l := cam_x - 1000.0
	var x_r := cam_x + 1000.0
	var pts := PackedVector2Array()
	pts.append(Vector2(x_l, base_y + 24.0))
	var k := int(ceil((x_l + off) / span))
	while float(k) * span - off < x_l:
		k += 1
	while true:
		var px: float = float(k) * span - off
		if px >= x_r:
			break
		var hn := 0.62 + 0.38 * sin(float(k) * 2.1 + float(seed_i) * 1.3)
		var hh := height * clampf(hn, 0.35, 1.0)
		pts.append(Vector2(px, base_y - hh))
		var vx := px + span * 0.5
		if vx < x_r:
			var hn2 := 0.55 + 0.35 * sin(float(k) * 3.7 + float(seed_i) * 0.9 + 1.0)
			var hv := height * 0.32 * clampf(hn2, 0.2, 1.0)
			pts.append(Vector2(vx, base_y - hv))
		k += 1
	pts.append(Vector2(x_r, base_y + 24.0))
	draw_colored_polygon(pts, col)


func _intro_mist(view_l: float, view_w: float, y: float, col: Color, t: float, count: int = 5, seed_i: int = 0) -> void:
	for i in range(count):
		var mw := 240.0 + float((i * 53 + seed_i * 29) % 140)
		var mx := view_l + fmod(float(i) * 331.0 + float(seed_i) * 71.0 + t * (6.0 + float(i % 3) * 2.0), maxf(1.0, view_w + 120.0)) - 60.0
		draw_rect(Rect2(mx, y + float((i + seed_i) % 3) * 8.0, mw, 8.0), col)
		draw_rect(Rect2(mx + mw * 0.22, y + 6.0 + float((i + seed_i) % 3) * 8.0, mw * 0.6, 5.0), Color(col.r, col.g, col.b, col.a * 0.7))


func _intro_birds(cam_x: float, base_y: float, t: float, col: Color, count: int = 4, seed_i: int = 0) -> void:
	for i in range(count):
		var bx := cam_x - 520.0 + float(i) * 96.0 + float((i * 37 + seed_i * 19) % 60) + sin(t * 0.8 + float(i)) * 26.0
		var by := base_y + float((i * 23) % 44) + sin(t * 1.6 + float(i) * 1.3) * 5.0
		var flap := sin(t * 5.2 + float(i) * 0.9) * 4.0
		draw_line(Vector2(bx - 9.0, by + flap), Vector2(bx, by), col, 1.6)
		draw_line(Vector2(bx, by), Vector2(bx + 9.0, by + flap), col, 1.6)


func _intro_flame_poly(x: float, base_y: float, w: float, h: float, sway: float, col: Color) -> void:
	draw_colored_polygon(PackedVector2Array([
		Vector2(x - w * 0.50, base_y), Vector2(x - w * 0.42, base_y - h * 0.30),
		Vector2(x - w * 0.22 + sway * 0.35, base_y - h * 0.62),
		Vector2(x + sway, base_y - h),
		Vector2(x + w * 0.20 + sway * 0.55, base_y - h * 0.58),
		Vector2(x + w * 0.44, base_y - h * 0.28), Vector2(x + w * 0.50, base_y),
	]), col)


func _intro_fire_pillar(x: float, base_y: float, w: float, h: float, t: float, seed_i: int, alpha: float = 1.0) -> void:
	var sway := sin(t * 5.2 + float(seed_i) * 1.7) * w * 0.30
	var flick := 0.86 + 0.14 * sin(t * 9.0 + float(seed_i) * 2.1)
	var hh := h * flick
	_intro_flame_poly(x, base_y, w, hh, sway, Color(0.88, 0.22, 0.10, 0.88 * alpha))
	_intro_flame_poly(x + w * 0.06, base_y, w * 0.68, hh * 0.78, sway * 0.8, Color(0.98, 0.46, 0.14, 0.92 * alpha))
	_intro_flame_poly(x - w * 0.04, base_y, w * 0.42, hh * 0.54, sway * 0.6, Color(1.0, 0.72, 0.28, 0.95 * alpha))
	_intro_flame_poly(x, base_y, w * 0.20, hh * 0.30, sway * 0.4, Color(1.0, 0.94, 0.68, 0.95 * alpha))
	# 옆으로 갈라지는 작은 불설기
	var sx := x + w * 0.52
	_intro_flame_poly(sx, base_y, w * 0.44, hh * 0.55, -sway * 0.7 + w * 0.12, Color(0.92, 0.30, 0.12, 0.78 * alpha))
	_intro_flame_poly(sx, base_y, w * 0.26, hh * 0.36, -sway * 0.5, Color(1.0, 0.64, 0.24, 0.86 * alpha))


func _intro_smoke_column(x: float, base_y: float, w: float, h: float, t: float, seed_i: int, col: Color, alpha: float = 0.82) -> void:
	# Sprint 36A-fix: 부드러운 원형 연기 덩어리가 위로 갈수록 퍼지며 흔들리는 연기 기둥
	var dir := 1.0 if seed_i % 2 == 0 else -1.0
	for i in range(14):
		var ft := float(i) / 13.0
		var sy := base_y - ft * h + sin(t * 1.2 + float(seed_i) * 0.7 + float(i) * 0.55) * 8.0
		var sx := x + sin(t * 0.9 + float(i) * 0.45 + float(seed_i)) * (10.0 + 26.0 * ft) + ft * 46.0 * dir
		var rr := w * (0.40 + ft * 0.95) * (0.86 + 0.14 * sin(float(i) * 2.3 + float(seed_i)))
		var a := alpha * (1.0 - ft * 0.70)
		draw_circle(Vector2(sx, sy), rr, Color(col.r, col.g, col.b, a * 0.55))
		draw_circle(Vector2(sx - rr * 0.45, sy + rr * 0.22), rr * 0.72, Color(col.r, col.g, col.b, a * 0.45))
		draw_circle(Vector2(sx + rr * 0.42, sy + rr * 0.18), rr * 0.66, Color(col.r, col.g, col.b, a * 0.40))
		if i < 5:
			draw_circle(Vector2(sx + sin(t * 2.0 + float(i)) * 6.0, sy + rr * 0.55), rr * 0.65, Color(0.98, 0.46, 0.16, a * 0.22))


func _intro_embers(x_l: float, x_r: float, base_y: float, t: float, count: int, seed_i: int, rise: float, col1: Color, col2: Color) -> void:
	for i in range(count):
		var ph := fmod(t * (0.20 + float((i * 13) % 7) * 0.035) + float(i) * 0.137 + float(seed_i) * 0.07, 1.0)
		var ex := x_l + fmod(float(i * 97 + seed_i * 41), maxf(1.0, x_r - x_l)) + sin(t * 2.4 + float(i)) * 22.0 + ph * 44.0
		var ey := base_y - ph * rise
		var sz := 3.0 if i % 3 == 0 else 2.0
		var c: Color = col1 if i % 2 == 0 else col2
		draw_rect(Rect2(ex, ey, sz, sz), Color(c.r, c.g, c.b, (1.0 - ph) * 0.95))


func _intro_grass_tufts(view_l: float, view_w: float, gy: float, col: Color, count: int, seed_i: int = 0) -> void:
	for i in range(count):
		var px := view_l + fmod(float(i * 173 + seed_i * 37), maxf(1.0, view_w))
		var hh := 4.0 + float((i * 7) % 5)
		draw_rect(Rect2(px, gy - hh, 2.0, hh), col)
		draw_rect(Rect2(px + 3.0, gy - hh * 0.7, 2.0, hh * 0.7), col)
		draw_rect(Rect2(px - 3.0, gy - hh * 0.6, 2.0, hh * 0.6), col)


func _intro_big_pine(x: float, base_y: float, h: float, col: Color, sway: float = 0.0) -> void:
	draw_rect(Rect2(x - 5.0, base_y - h * 0.55, 10.0, h * 0.55), col.darkened(0.28))
	draw_colored_polygon(PackedVector2Array([Vector2(x - 46.0, base_y - h * 0.42), Vector2(x - 26.0 + sway, base_y - h * 0.72), Vector2(x - 4.0, base_y - h * 0.60), Vector2(x - 24.0, base_y - h * 0.52)]), col)
	draw_colored_polygon(PackedVector2Array([Vector2(x + 44.0, base_y - h * 0.46), Vector2(x + 22.0 + sway, base_y - h * 0.76), Vector2(x + 4.0, base_y - h * 0.62), Vector2(x + 22.0, base_y - h * 0.55)]), col)
	draw_colored_polygon(PackedVector2Array([Vector2(x - 52.0, base_y - h * 0.64), Vector2(x - 12.0 + sway, base_y - h * 0.86), Vector2(x + 44.0, base_y - h * 0.64), Vector2(x + 14.0, base_y - h * 0.72), Vector2(x - 18.0, base_y - h * 0.72)]), col.lightened(0.05))
	draw_colored_polygon(PackedVector2Array([Vector2(x - 36.0, base_y - h * 0.84), Vector2(x + sway, base_y - h), Vector2(x + 36.0, base_y - h * 0.84), Vector2(x, base_y - h * 0.90)]), col.lightened(0.08))


func _intro_burning_ruin(x: float, base_y: float, w: float, h: float, t: float, seed_i: int) -> void:
	# 무너지는 전각 실루엣 — 기울어진 들보·부서진 기둥·안쪽에서 타오르는 화광
	var lean := 0.10 * (1.0 if seed_i % 2 == 0 else -1.0)
	var skew := sin(t * 0.7 + float(seed_i)) * 2.0
	# 기둥 잔해 3개 (높이가 제각각)
	var px_list := [-0.34, 0.02, 0.32]
	var ph_list := [0.62, 0.88, 0.48]
	for i in range(3):
		var px: float = x + float(px_list[i]) * w
		var phh: float = h * float(ph_list[i])
		draw_rect(Rect2(px - w * 0.035, base_y - phh, w * 0.07, phh), Color(0.10, 0.07, 0.08))
	# 무너져 내린 지붕 (한쪽이 떨어진 들보)
	draw_colored_polygon(PackedVector2Array([
		Vector2(x - w * 0.52, base_y - h * 0.66), Vector2(x - w * 0.30, base_y - h * 0.92 + skew),
		Vector2(x + w * 0.20, base_y - h * 0.80 + lean * h), Vector2(x + w * 0.44, base_y - h * 0.52),
		Vector2(x + w * 0.10, base_y - h * 0.60), Vector2(x - w * 0.28, base_y - h * 0.55),
	]), Color(0.09, 0.06, 0.07))
	draw_colored_polygon(PackedVector2Array([
		Vector2(x - w * 0.46, base_y - h * 0.74), Vector2(x + w * 0.06, base_y - h * 0.90 + skew), Vector2(x + w * 0.42, base_y - h * 0.70), Vector2(x - w * 0.02, base_y - h * 0.78),
	]), Color(0.14, 0.10, 0.10))
	# 들보 하나가 비스듬히 걸려 있다
	draw_line(Vector2(x + w * 0.06, base_y - h * 0.86), Vector2(x + w * 0.48, base_y - h * 0.38), Color(0.12, 0.08, 0.08), maxf(4.0, w * 0.045))
	# 안쪽에서 새어 나오는 불빛
	draw_circle(Vector2(x, base_y - h * 0.38), w * 0.42, Color(0.98, 0.42, 0.14, 0.20 + 0.06 * sin(t * 6.0 + float(seed_i))))
	draw_rect(Rect2(x - w * 0.28, base_y - h * 0.36, w * 0.56, h * 0.36), Color(1.0, 0.54, 0.16, 0.32 + 0.08 * sin(t * 7.0 + float(seed_i))))
	# 잔불
	for i in range(3):
		var fx := x + (float(i) - 1.0) * w * 0.22
		var fh := h * (0.34 + 0.10 * sin(t * 6.0 + float(i) * 1.4 + float(seed_i)))
		_intro_fire_pillar(fx, base_y - h * 0.04, w * 0.18, fh, t, seed_i + i, 0.92)


func _intro_scene_peaceful_palace(view_l: float, view_top: float, view_w: float, view_h: float, gy: float, cam_x: float, t: float, el: float, _prog: float) -> void:
	# 장면 1: 어린 세자와 아버지 왕, 평화로운 궁궐
	# Sprint 36A-fix: 월페이퍼 구도 — 해·구름 3겹·산 3겹·안개·소나무숲·궁궐 전각 2동·연못 반사로 화면을 밀도 있게 채우고 인물을 12~14%로 키운다
	_intro_grad(view_l, view_top, view_w, view_h, gy, TOKEN_HANJI_TOP, TOKEN_HANJI_BOT, 30)
	var sun_x := cam_x + 260.0
	var sun_y := 148.0
	var sun_p := 0.9 + 0.1 * sin(t * 0.9)
	# 해 광선 (부채꼴)
	for i in range(7):
		var ang := -PI * 0.92 + float(i) * 0.22 + sin(t * 0.5 + float(i)) * 0.015
		var r0 := 54.0
		var r1 := 300.0
		var p1 := Vector2(sun_x + cos(ang - 0.035) * r1, sun_y + sin(ang - 0.035) * r1)
		var p2 := Vector2(sun_x + cos(ang + 0.035) * r1, sun_y + sin(ang + 0.035) * r1)
		draw_colored_polygon(PackedVector2Array([Vector2(sun_x + cos(ang) * r0, sun_y + sin(ang) * r0), p1, p2]), Color(TOKEN_GOLD.r, TOKEN_GOLD.g, TOKEN_GOLD.b, 0.055 * sun_p))
	draw_circle(Vector2(sun_x, sun_y), 104.0, Color(TOKEN_GOLD.r, TOKEN_GOLD.g, TOKEN_GOLD.b, 0.14 * sun_p))
	draw_circle(Vector2(sun_x, sun_y), 66.0, Color(TOKEN_GOLD.r, TOKEN_GOLD.g, TOKEN_GOLD.b, 0.22 * sun_p))
	draw_circle(Vector2(sun_x, sun_y), 42.0, Color(TOKEN_GOLD.r, TOKEN_GOLD.g, TOKEN_GOLD.b, 0.94))
	draw_circle(Vector2(sun_x, sun_y), 27.0, TOKEN_GOLD.lerp(Color(1.0, 0.98, 0.92), 0.55))
	# 구름 3겹
	_intro_cloud_band(cam_x, 64.0, t, Color(1.0, 0.96, 0.88, 0.30), 5, 4.0, 1.0, 14.0, 1)
	_intro_cloud_band(cam_x, 138.0, t, Color(1.0, 0.92, 0.80, 0.24), 6, 7.0, 0.82, 12.0, 2)
	_intro_cloud_band(cam_x, 232.0, t, Color(1.0, 0.88, 0.74, 0.17), 5, 10.0, 0.66, 10.0, 3)
	_intro_birds(cam_x - 120.0, 188.0, t, Color(0.24, 0.22, 0.26, 0.55), 5, 1)
	# 먼 산 3겹 (수묵 농담)
	_intro_ridge(cam_x, gy - 26.0, 168.0, Color(0.44, 0.52, 0.58, 0.52), 0.10, 400.0, 1)
	_intro_ridge(cam_x, gy - 18.0, 116.0, Color(0.34, 0.42, 0.44, 0.64), 0.20, 320.0, 2)
	_intro_ridge(cam_x, gy - 10.0, 70.0, Color(0.25, 0.34, 0.31, 0.76), 0.34, 236.0, 3)
	_intro_mist(view_l, view_w, gy - 86.0, Color(1.0, 0.94, 0.86, 0.13), t, 6, 1)
	_intro_mist(view_l, view_w, gy - 58.0, Color(1.0, 0.92, 0.82, 0.10), t, 5, 2)
	# 중경 소나무숲 + 큰 소나무
	_intro_pines(view_l, view_w, gy - 18.0, Color(0.19, 0.29, 0.25, 0.88), 74.0, 1)
	_intro_big_pine(cam_x - 352.0, gy, 168.0, Color(0.15, 0.26, 0.21, 0.95), sin(t * 1.2) * 4.0)
	_intro_big_pine(cam_x + 470.0, gy, 196.0, Color(0.14, 0.24, 0.20, 0.95), sin(t * 1.1 + 1.0) * 4.0)
	# 궁궐 전각 2동 (왼쪽 작은 전각 + 오른쪽 본전)
	_intro_palace(cam_x - 250.0, gy, 0.46, false, t, true)
	_intro_palace(cam_x + 250.0, gy, 0.96, false, t, true)
	# 궁장 담장 (본전 앞)
	draw_rect(Rect2(cam_x + 66.0, gy - 30.0, 120.0, 30.0), Color(0.30, 0.24, 0.22))
	draw_rect(Rect2(cam_x + 62.0, gy - 36.0, 128.0, 7.0), Color(0.13, 0.14, 0.18))
	# 마당 (근경 흙·풀)
	draw_rect(Rect2(view_l, gy - 4.0, view_w, 8.0), Color(0.32, 0.40, 0.30, 0.96))
	draw_rect(Rect2(view_l, gy + 2.0, view_w, maxf(2.0, view_top + view_h - gy)), Color(0.50, 0.44, 0.34, 0.96))
	_intro_grass_tufts(view_l, view_w, gy - 2.0, Color(0.24, 0.34, 0.24, 0.9), 42, 1)
	# 석등 2기
	for li in range(2):
		var lx := cam_x + (120.0 if li == 0 else 410.0)
		draw_rect(Rect2(lx - 4.0, gy - 34.0, 8.0, 34.0), Color(0.46, 0.44, 0.42))
		draw_rect(Rect2(lx - 11.0, gy - 46.0, 22.0, 14.0), Color(0.36, 0.34, 0.34))
		draw_rect(Rect2(lx - 6.0, gy - 42.0, 12.0, 8.0), Color(TOKEN_GOLD.r, TOKEN_GOLD.g, TOKEN_GOLD.b, 0.85 + 0.15 * sin(t * 3.0 + float(li))))
		draw_circle(Vector2(lx, gy - 40.0), 20.0, Color(TOKEN_GOLD.r, TOKEN_GOLD.g, TOKEN_GOLD.b, 0.12))
	# 아버지 왕과 어린 세자 — 키움(왕 96px·세자 98px, 12~14%)
	var king_x2 := cam_x + 26.0
	var child_x2 := cam_x - 74.0
	_intro_sprite_king(king_x2, gy, 1.50, 1.0)
	# 왕의 손을 잡은 어린 세자
	_intro_sprite_child_prince(child_x2, gy, 1.75, 1.0)
	draw_line(Vector2(child_x2 + 12.0, gy - 58.0), Vector2(king_x2 - 16.0, gy - 56.0), Color(0.95, 0.84, 0.72), 3.0)
	_draw_nameplate(child_x2, gy - 56.0 * 1.75 - 16.0, "어린 세자", Color(1.0, 0.92, 0.64))
	_draw_nameplate(king_x2, gy - 64.0 * 1.50 - 16.0, "아버지 왕", Color(1.0, 0.88, 0.60))
	# 흩날리는 꽃잎 (잔잔한 애니메이션)
	for i in range(18):
		var pet := fmod(float(i) * 0.19 + t * 0.06, 1.0)
		var ppx := view_l + fmod(float(i * 211) + t * (14.0 + float(i % 3) * 6.0) + sin(t * 1.2 + float(i)) * 24.0, view_w)
		var ppy := 110.0 + pet * 400.0
		draw_rect(Rect2(ppx, ppy, 4.0, 3.0), Color(1.0, 0.86, 0.90, 0.55 * (1.0 - pet * 0.5)))
	# 전경 연못 — 궁궐 등불·황혼 해가 물결에 금빛으로 반사
	_intro_water_front(view_l, view_w, gy, t, cam_x + 250.0, TOKEN_GOLD, cam_x - 40.0, TOKEN_HANJI_BOT, TOKEN_NIGHT_BOT.lerp(TOKEN_NIGHT_TOP, 0.30))


func _intro_scene_rebellion_exile(view_l: float, view_top: float, view_w: float, view_h: float, gy: float, cam_x: float, t: float, el: float, prog: float) -> void:
	# 장면 2: 반란 — 아버지가 권좌에서 밀려나고, 어린 세자는 유배 섬으로
	# Sprint 36A-fix: 별·붉은 달·구름·산 3겹·불타는 궁궐 화염/연기 기둥·반란군·바다 반사·유배 배(세자 확대)
	_intro_grad(view_l, view_top, view_w, view_h, gy, TOKEN_NIGHT_TOP, TOKEN_NIGHT_BOT.lerp(TOKEN_HANJI_BOT, 0.24), 30)
	_intro_stars(view_l, view_w, t, 46, Color(0.86, 0.90, 1.0, 0.72), 2)
	# 연기 구름 + 달빛 구름
	_intro_cloud_band(cam_x, 84.0, t, Color(0.09, 0.07, 0.11, 0.38), 6, 8.0, 1.0, 16.0, 2)
	_intro_cloud_band(cam_x, 168.0, t, Color(0.22, 0.12, 0.14, 0.26), 5, 12.0, 0.8, 12.0, 3)
	# 붉은 달
	var moon_x := cam_x + 248.0
	var moon_y := 122.0
	draw_circle(Vector2(moon_x, moon_y), 82.0, Color(TOKEN_HANJI_BOT.r, TOKEN_HANJI_BOT.g, TOKEN_HANJI_BOT.b, 0.12))
	draw_circle(Vector2(moon_x, moon_y), 52.0, Color(TOKEN_HANJI_BOT.r, TOKEN_HANJI_BOT.g, TOKEN_HANJI_BOT.b, 0.24))
	draw_circle(Vector2(moon_x, moon_y), 30.0, Color(TOKEN_HANJI_BOT.r, TOKEN_HANJI_BOT.g, TOKEN_HANJI_BOT.b, 0.74))
	_intro_birds(cam_x + 60.0, 176.0, t, Color(0.08, 0.06, 0.10, 0.70), 4, 2)
	# 먼 산 3겹
	_intro_ridge(cam_x, gy - 34.0, 150.0, Color(0.24, 0.16, 0.22, 0.72), 0.10, 360.0, 4)
	_intro_ridge(cam_x, gy - 24.0, 104.0, Color(0.18, 0.12, 0.18, 0.80), 0.22, 280.0, 5)
	_intro_ridge(cam_x, gy - 12.0, 62.0, Color(0.13, 0.09, 0.14, 0.88), 0.36, 210.0, 6)
	_intro_mist(view_l, view_w, gy - 72.0, Color(0.42, 0.26, 0.30, 0.14), t, 5, 2)
	# 왼쪽: 불타는 궁궐 (확대) + 화염 기둥 + 연기 기둥
	var pal_x := cam_x - 252.0
	_intro_palace(pal_x, gy, 0.96, true, t, false)
	for fi in range(5):
		var fpx := pal_x - 150.0 + float(fi) * 74.0
		_intro_fire_pillar(fpx, gy - 128.0, 42.0 + float((fi * 7) % 14), 86.0 + float((fi * 11) % 30), t, fi + 2, 0.95)
	_intro_smoke_column(pal_x - 176.0, gy - 150.0, 74.0, 360.0, t, 1, Color(0.08, 0.06, 0.09), 0.80)
	_intro_smoke_column(pal_x - 40.0, gy - 164.0, 86.0, 420.0, t, 2, Color(0.10, 0.07, 0.10), 0.76)
	_intro_smoke_column(pal_x + 104.0, gy - 146.0, 62.0, 320.0, t, 3, Color(0.08, 0.06, 0.09), 0.72)
	_intro_embers(pal_x - 260.0, pal_x + 260.0, gy - 120.0, t, 22, 2, 250.0, Color(1.0, 0.72, 0.28), Color(1.0, 0.48, 0.18))
	# 반란군 창병 6인 (키움 ~66px)
	for i in range(6):
		var rx := cam_x - 560.0 + float(i) * 50.0
		var rh := 54.0 + float((i * 7) % 12)
		draw_colored_polygon(PackedVector2Array([Vector2(rx - 13.0, gy), Vector2(rx - 8.0, gy - rh), Vector2(rx + 8.0, gy - rh), Vector2(rx + 13.0, gy)]), Color(0.08, 0.06, 0.09, 0.94))
		draw_rect(Rect2(rx - 9.0, gy - rh - 15.0, 18.0, 15.0), Color(0.08, 0.06, 0.09, 0.94))
		draw_line(Vector2(rx + 12.0, gy), Vector2(rx + 18.0, gy - rh - 44.0 + sin(t * 4.0 + float(i)) * 2.0), Color(0.14, 0.11, 0.12, 0.95), 3.0)
		draw_colored_polygon(PackedVector2Array([Vector2(rx + 15.0, gy - rh - 44.0 + sin(t * 4.0 + float(i)) * 2.0), Vector2(rx + 24.0, gy - rh - 56.0), Vector2(rx + 22.0, gy - rh - 40.0)]), Color(0.72, 0.74, 0.78, 0.9))
	# 밀려난 아버지 왕 (무릎 꿇은 실루엣 — 확대 ~86px) + 떨어진 금빛 왕관
	var kfx := cam_x - 48.0
	draw_rect(Rect2(kfx - 30.0, gy - 3.0, 62.0, 3.0), Color(0.04, 0.03, 0.04, 0.32))
	draw_colored_polygon(PackedVector2Array([Vector2(kfx - 22.0, gy), Vector2(kfx - 17.0, gy - 52.0), Vector2(kfx + 15.0, gy - 52.0), Vector2(kfx + 30.0, gy), Vector2(kfx + 7.0, gy)]), Color(0.44, 0.12, 0.14, 0.96))
	draw_rect(Rect2(kfx - 17.0, gy - 52.0, 30.0, 4.0), Color(0.94, 0.78, 0.34, 0.9))
	draw_rect(Rect2(kfx - 13.0, gy - 74.0, 24.0, 22.0), Color(0.91, 0.79, 0.67, 0.96))
	draw_rect(Rect2(kfx - 13.0, gy - 74.0, 8.0, 22.0), Color(0.78, 0.64, 0.52, 0.96))
	draw_rect(Rect2(kfx - 15.0, gy - 83.0, 28.0, 10.0), Color(0.26, 0.24, 0.28, 0.96))
	_draw_nameplate(kfx, gy - 100.0, "밀려난 아버지 왕", Color(1.0, 0.86, 0.70))
	var crown_x := kfx + 62.0
	draw_circle(Vector2(crown_x, gy - 14.0), 30.0, Color(1.0, 0.84, 0.34, 0.18 + 0.05 * sin(t * 3.0)))
	draw_colored_polygon(PackedVector2Array([Vector2(crown_x - 20.0, gy - 6.0), Vector2(crown_x - 20.0, gy - 22.0), Vector2(crown_x - 10.0, gy - 13.0), Vector2(crown_x, gy - 27.0), Vector2(crown_x + 10.0, gy - 13.0), Vector2(crown_x + 20.0, gy - 22.0), Vector2(crown_x + 20.0, gy - 6.0)]), Color(1.0, 0.84, 0.32))
	# 왼쪽 기슭(궁궐·반란·밀려난 왕이 있는 땅)
	var shore_x := cam_x + 58.0
	draw_rect(Rect2(view_l, gy - 10.0, maxf(0.0, shore_x - view_l), 12.0), Color(0.28, 0.30, 0.24))
	_intro_grass_tufts(view_l, maxf(0.0, shore_x - view_l), gy - 8.0, Color(0.16, 0.22, 0.16, 0.9), 20, 2)
	# 오른쪽: 바다와 유배 길 — 어린 세자를 태운 배
	var sea_w := maxf(0.0, view_l + view_w - shore_x)
	draw_rect(Rect2(shore_x, gy - 88.0, sea_w, 88.0), Color(0.09, 0.18, 0.27, 0.97))
	draw_rect(Rect2(shore_x, gy - 88.0, sea_w, 3.0), Color(0.80, 0.84, 0.88, 0.24))
	for i in range(8):
		var wx := shore_x + fmod(float(i * 240) + t * 12.0, maxf(1.0, sea_w))
		if wx + 84.0 <= view_l + view_w:
			draw_rect(Rect2(wx, gy - 70.0 + float(i % 4) * 15.0, 84.0, 3.0), Color(0.72, 0.84, 0.90, 0.16))
	# 바다 위 붉은 달·불빛 수직 반사
	_intro_water_streaks(cam_x + 230.0, gy - 84.0, gy - 4.0, t, TOKEN_HANJI_BOT, 7, 30.0)
	_intro_water_streaks(cam_x + 120.0, gy - 76.0, gy - 6.0, t, TOKEN_GOLD, 5, 24.0)
	# 유배 섬 실루엣 (오른쪽 먼 곳) + 소나무
	draw_colored_polygon(PackedVector2Array([Vector2(cam_x + 400.0, gy - 88.0), Vector2(cam_x + 470.0, gy - 128.0), Vector2(cam_x + 560.0, gy - 110.0), Vector2(cam_x + 640.0, gy - 88.0)]), Color(0.15, 0.23, 0.28, 0.92))
	draw_colored_polygon(PackedVector2Array([Vector2(cam_x + 470.0, gy - 126.0), Vector2(cam_x + 480.0, gy - 152.0), Vector2(cam_x + 490.0, gy - 126.0)]), Color(0.13, 0.20, 0.24, 0.9))
	draw_colored_polygon(PackedVector2Array([Vector2(cam_x + 540.0, gy - 110.0), Vector2(cam_x + 552.0, gy - 140.0), Vector2(cam_x + 564.0, gy - 110.0)]), Color(0.13, 0.20, 0.24, 0.9))
	# 배가 오른쪽으로 천천히 멀어진다 (확대: 돛·선체·세자 84px)
	var boat_p := clampf(prog * 0.85 + 0.05, 0.0, 1.0)
	var bx := lerpf(cam_x + 120.0, cam_x + 370.0, _intro_ease_in_out(boat_p))
	var by := gy - 60.0 + sin(t * 2.2) * 2.5
	draw_colored_polygon(PackedVector2Array([Vector2(bx - 56.0, by), Vector2(bx + 56.0, by), Vector2(bx + 38.0, by + 18.0), Vector2(bx - 38.0, by + 18.0)]), Color(0.34, 0.22, 0.14))
	draw_rect(Rect2(bx - 52.0, by, 104.0, 4.0), Color(0.46, 0.32, 0.20))
	draw_rect(Rect2(bx - 3.0, by - 92.0, 4.0, 92.0), Color(0.42, 0.30, 0.18))
	draw_colored_polygon(PackedVector2Array([Vector2(bx + 1.0, by - 92.0), Vector2(bx + 58.0, by - 64.0 + sin(t * 3.0) * 2.0), Vector2(bx + 1.0, by - 36.0)]), Color(0.74, 0.68, 0.54, 0.94))
	draw_rect(Rect2(bx - 58.0, by + 4.0, 116.0, 2.0), Color(0.80, 0.84, 0.88, 0.22))
	_intro_sprite_child_prince(bx - 16.0, by + 4.0, 1.55, 1.0)
	_draw_nameplate(bx, by - 56.0 * 1.55 - 22.0, "유배 길의 어린 세자", Color(0.80, 0.90, 1.0))
	# 둑(기슭 흙)과 전경 물가 — 불빛·달빛 반사
	draw_rect(Rect2(view_l, gy - 3.0, view_w, 7.0), Color(0.24, 0.18, 0.16))
	_intro_water_front(view_l, view_w, gy, t, cam_x + 230.0, TOKEN_HANJI_BOT, cam_x - 250.0, TOKEN_GOLD, TOKEN_NIGHT_BOT.lerp(TOKEN_NIGHT_TOP, 0.25))


func _intro_scene_hanyang_ruins(view_l: float, view_top: float, view_w: float, view_h: float, gy: float, cam_x: float, t: float, el: float, prog: float) -> void:
	# 장면 3: 찬탈자가 귀신에 씌어 도깨비를 불러들이고, 폐허가 된 본토에 보랏빛 귀문이 열린다
	# Sprint 36A-fix: 별·붉은 달·연기 기둥·산 3겹·불타는 궁궐·보랏빛 귀문(문설주)·확대된 찬탈자/도깨비 실루엣
	_intro_grad(view_l, view_top, view_w, view_h, gy, TOKEN_NIGHT_TOP, TOKEN_NIGHT_BOT.lerp(TOKEN_HANJI_BOT, 0.18), 30)
	_intro_stars(view_l, view_w, t, 40, Color(0.84, 0.86, 1.0, 0.62), 3)
	_intro_cloud_band(cam_x, 78.0, t, Color(0.09, 0.07, 0.12, 0.36), 6, 7.0, 1.0, 16.0, 4)
	_intro_cloud_band(cam_x, 166.0, t, Color(0.18, 0.10, 0.16, 0.24), 5, 11.0, 0.8, 12.0, 5)
	# 붉은 달
	draw_circle(Vector2(cam_x + 246.0, 130.0), 86.0, Color(TOKEN_HANJI_BOT.r, TOKEN_HANJI_BOT.g, TOKEN_HANJI_BOT.b, 0.12))
	draw_circle(Vector2(cam_x + 246.0, 130.0), 56.0, Color(TOKEN_HANJI_BOT.r, TOKEN_HANJI_BOT.g, TOKEN_HANJI_BOT.b, 0.24))
	draw_circle(Vector2(cam_x + 246.0, 130.0), 32.0, Color(TOKEN_HANJI_BOT.r, TOKEN_HANJI_BOT.g, TOKEN_HANJI_BOT.b, 0.74))
	# 먼 산 3겹
	_intro_ridge(cam_x, gy - 30.0, 132.0, Color(0.20, 0.12, 0.18, 0.70), 0.10, 360.0, 7)
	_intro_ridge(cam_x, gy - 20.0, 92.0, Color(0.15, 0.09, 0.15, 0.80), 0.22, 280.0, 8)
	_intro_ridge(cam_x, gy - 10.0, 56.0, Color(0.11, 0.07, 0.12, 0.88), 0.36, 210.0, 9)
	# 불타는 궁궐 (오른쪽)
	var px := cam_x + 168.0
	_intro_palace(px, gy, 0.92, true, t, false)
	var fire_amp := 0.78 + 0.34 * sin(prog * PI)
	for i in range(6):
		var fx := px - 144.0 + float(i) * 58.0
		_intro_fire_pillar(fx, gy - 136.0, 40.0, (72.0 + float((i * 17) % 26)) * fire_amp, t, i + 12, 0.94)
	_intro_smoke_column(px - 120.0, gy - 150.0, 76.0, 400.0, t, 4, Color(0.09, 0.07, 0.10), 0.78)
	_intro_smoke_column(px + 20.0, gy - 160.0, 88.0, 440.0, t, 5, Color(0.11, 0.08, 0.11), 0.74)
	_intro_smoke_column(px + 150.0, gy - 140.0, 62.0, 340.0, t, 6, Color(0.08, 0.06, 0.09), 0.70)
	_intro_embers(px - 220.0, px + 220.0, gy - 110.0, t, 22, 4, 260.0, Color(1.0, 0.72, 0.28), Color(1.0, 0.48, 0.18))
	# 땅 (폐허)
	draw_rect(Rect2(view_l, gy, view_w, maxf(2.0, view_top + view_h - gy)), Color(0.12, 0.09, 0.11))
	# 왼쪽 폐허 마을 — 무너진 지붕 능선과 잔불·연기로 화면 왼쪽을 채운다
	for hi in range(8):
		var hx3 := cam_x - 640.0 + float(hi) * 80.0
		if hx3 < cam_x - 380.0:
			draw_colored_polygon(PackedVector2Array([Vector2(hx3 - 34.0, gy - 4.0), Vector2(hx3, gy - 36.0 - float((hi * 7) % 12)), Vector2(hx3 + 34.0, gy - 4.0)]), Color(0.14, 0.10, 0.12))
			draw_rect(Rect2(hx3 - 24.0, gy - 18.0, 48.0, 14.0), Color(0.11, 0.08, 0.10))
			if hi % 2 == 0:
				_intro_fire_pillar(hx3 + 8.0, gy - 26.0, 18.0, 30.0 + float((hi * 5) % 14), t, 100 + hi, 0.82)
	_intro_smoke_column(cam_x - 520.0, gy - 36.0, 56.0, 260.0, t, 31, Color(0.09, 0.07, 0.10), 0.66)
	_intro_mist(view_l, view_w, gy - 54.0, Color(0.46, 0.28, 0.52, 0.10), t, 5, 3)
	# 보랏빛 귀문 2곳 (맥동) — 문설주·상인방·소용돌이
	for gi in range(2):
		var gxp := cam_x - 20.0 - float(gi) * 260.0
		var pulse := 0.74 + 0.14 * sin(t * 2.6 + float(gi) * 1.7)
		draw_circle(Vector2(gxp, gy - 86.0), 118.0, Color(TOKEN_PURPLE.r, TOKEN_PURPLE.g, TOKEN_PURPLE.b, 0.12 * pulse))
		draw_circle(Vector2(gxp, gy - 86.0), 76.0, Color(TOKEN_PURPLE.r, TOKEN_PURPLE.g, TOKEN_PURPLE.b, 0.20 * pulse))
		draw_rect(Rect2(gxp - 36.0, gy - 178.0, 12.0, 178.0), TOKEN_PURPLE.darkened(0.52))
		draw_rect(Rect2(gxp + 24.0, gy - 178.0, 12.0, 178.0), TOKEN_PURPLE.darkened(0.52))
		draw_rect(Rect2(gxp - 46.0, gy - 194.0, 92.0, 18.0), TOKEN_PURPLE.darkened(0.64))
		draw_rect(Rect2(gxp - 48.0, gy - 194.0, 96.0, 4.0), Color(TOKEN_PURPLE.r, TOKEN_PURPLE.g, TOKEN_PURPLE.b, 0.9))
		draw_rect(Rect2(gxp - 22.0, gy - 170.0, 44.0, 170.0), Color(TOKEN_PURPLE.r, TOKEN_PURPLE.g, TOKEN_PURPLE.b, pulse * 0.92))
		draw_rect(Rect2(gxp - 10.0, gy - 130.0, 20.0, 26.0), Color(0.90, 0.78, 1.0, 0.55 + 0.25 * sin(t * 4.0 + float(gi))))
		draw_rect(Rect2(gxp - 4.0, gy - 96.0, 8.0, 52.0), Color(0.10, 0.05, 0.14, 0.75))
		_draw_nameplate(gxp, gy - 210.0, "보랏빛 귀문", Color(0.96, 0.72, 1.0))
	# 귀신 들린 찬탈자 — 왕좌 위에 앉아 보랏빛 귀기가 감돈다 (확대)
	var ux := cam_x - 440.0
	draw_rect(Rect2(ux - 50.0, gy - 16.0, 100.0, 16.0), Color(0.16, 0.14, 0.18))
	draw_rect(Rect2(ux - 42.0, gy - 98.0, 84.0, 84.0), Color(0.14, 0.12, 0.18))
	draw_rect(Rect2(ux - 48.0, gy - 120.0, 96.0, 24.0), Color(0.10, 0.08, 0.14))
	draw_rect(Rect2(ux - 24.0, gy - 80.0, 48.0, 66.0), Color(0.22, 0.14, 0.28))
	draw_rect(Rect2(ux - 14.0, gy - 100.0, 28.0, 20.0), Color(0.86, 0.78, 0.78))
	draw_colored_polygon(PackedVector2Array([Vector2(ux - 16.0, gy - 100.0), Vector2(ux, gy - 122.0), Vector2(ux + 16.0, gy - 100.0)]), Color(0.20, 0.14, 0.24))
	draw_circle(Vector2(ux - 5.0, gy - 93.0), 3.0, Color(0.84, 0.54, 1.0))
	draw_circle(Vector2(ux + 5.0, gy - 93.0), 3.0, Color(0.84, 0.54, 1.0))
	# 보랏빛 귀기 (머리 위로 피어오름)
	for gi in range(6):
		var gp := fmod(t * 0.45 + float(gi) * 0.19, 1.0)
		var gxx := ux + sin(t * 1.6 + float(gi) * 1.4) * 24.0
		var gyy := gy - 122.0 - gp * 100.0
		draw_circle(Vector2(gxx, gyy), 18.0 * (1.0 - gp * 0.5), Color(0.60, 0.30, 0.88, (1.0 - gp) * 0.42))
	draw_circle(Vector2(ux, gy - 84.0), 78.0, Color(0.52, 0.24, 0.74, 0.12 + 0.05 * sin(t * 3.0)))
	_draw_nameplate(ux, gy - 142.0, "찬탈자 — 귀신에 씌이다", Color(0.92, 0.70, 1.0))
	# 도깨비 실루엣 4 (뿔·방망이·보랏빛 눈) — 키움(약 76px)
	for di in range(4):
		var dx := cam_x - 690.0 + float(di) * 62.0 + fmod(t * 10.0, 40.0) - 20.0
		_intro_dokkaebi_sil(dx, gy, 1.48 + float(di % 2) * 0.10, 0.95, t, 1.0)
	_draw_nameplate(cam_x - 576.0 + fmod(t * 10.0, 40.0), gy - 92.0, "도깨비", Color(0.86, 0.70, 1.0))
	# 폐허 돌무더기·부러진 기둥
	for i in range(7):
		var rx := view_l + fmod(float(i * 211) + 40.0, view_w)
		draw_rect(Rect2(rx, gy - 12.0, 32.0, 12.0), Color(0.19, 0.15, 0.17))
		draw_rect(Rect2(rx + 10.0, gy - 22.0, 20.0, 10.0), Color(0.23, 0.19, 0.21))
	draw_rect(Rect2(cam_x - 220.0, gy - 54.0, 10.0, 54.0), Color(0.15, 0.12, 0.15))
	draw_rect(Rect2(cam_x + 380.0, gy - 40.0, 9.0, 40.0), Color(0.15, 0.12, 0.15))
	# 전경 물가 — 보랏빛 귀문과 불빛이 물결에 길게 반사
	_intro_water_front(view_l, view_w, gy, t, cam_x - 20.0, TOKEN_PURPLE, cam_x + 168.0, TOKEN_GOLD, TOKEN_NIGHT_BOT.lerp(TOKEN_NIGHT_TOP, 0.20))


func _intro_scene_general_seal(view_l: float, view_top: float, view_w: float, view_h: float, gy: float, cam_x: float, t: float, el: float, _prog: float) -> void:
	# 장면 4: 불타는 도성 — 장군이 활잡이에게 어보를 맡긴다
	#  Sprint 36A-fix: 화염·연기 기둥·붉은 화재 하늘빛·불티·무너지는 전각 실루엣으로 '불타는 도성'이 한눈에 읽히게 재구성.
	#  등장 인물은 장군·활잡이 둘뿐(세자·도깨비 실루엣 없음). 전경은 도성 해자 물가 — 불빛이 수직으로 반사.
	var sky_top4 := TOKEN_NIGHT_BOT.lerp(Color(0.26, 0.08, 0.08), 0.58)
	var sky_bot4 := TOKEN_HANJI_BOT.lerp(Color(0.84, 0.24, 0.08), 0.68)
	_intro_grad(view_l, view_top, view_w, view_h, gy, sky_top4, sky_bot4, 30)
	# 화재 하늘빛 — 지평선에 붉은 노을/화광 띠 + 붉은 해
	var fire_x := cam_x - 210.0
	for i in range(7):
		var band_y := gy - 26.0 - float(i) * 30.0
		var ba := 0.16 - float(i) * 0.018
		draw_rect(Rect2(view_l, band_y, view_w, 30.0), Color(1.0, 0.36, 0.12, ba))
	draw_circle(Vector2(fire_x, gy - 120.0), 250.0, Color(1.0, 0.42, 0.16, 0.11))
	draw_circle(Vector2(fire_x, gy - 120.0), 150.0, Color(1.0, 0.50, 0.18, 0.15))
	draw_circle(Vector2(fire_x, gy - 126.0), 84.0, Color(1.0, 0.46, 0.16, 0.18))
	draw_circle(Vector2(fire_x, gy - 134.0), 44.0, Color(1.0, 0.72, 0.36, 0.78))
	draw_circle(Vector2(fire_x, gy - 134.0), 28.0, Color(1.0, 0.88, 0.60, 0.84))
	# 화광에 물든 구름 3겹 (아래가 붉게 빛난다)
	_intro_cloud_band(cam_x, 60.0, t, Color(0.16, 0.08, 0.10, 0.42), 6, 7.0, 1.0, 17.0, 4)
	_intro_cloud_band(cam_x, 136.0, t, Color(0.24, 0.10, 0.10, 0.36), 6, 11.0, 0.86, 14.0, 5)
	_intro_cloud_band(cam_x, 224.0, t, Color(0.40, 0.14, 0.10, 0.30), 5, 15.0, 0.74, 12.0, 6)
	for i in range(5):
		var cux := cam_x - 900.0 + fmod(float(i) * 380.0 + t * 7.0, 1800.0)
		var cuy := 210.0 + float((i * 31) % 40)
		draw_rect(Rect2(cux, cuy + 12.0, 200.0, 4.0), Color(1.0, 0.46, 0.16, 0.34))
		draw_rect(Rect2(cux + 40.0, cuy + 6.0, 110.0, 3.0), Color(1.0, 0.60, 0.24, 0.30))
	# 먼 산 3겹 (화광에 물든 자줏빛 먹)
	_intro_ridge(cam_x, gy - 34.0, 150.0, Color(0.22, 0.12, 0.14, 0.78), 0.10, 360.0, 10)
	_intro_ridge(cam_x, gy - 22.0, 104.0, Color(0.16, 0.09, 0.12, 0.86), 0.22, 280.0, 11)
	_intro_ridge(cam_x, gy - 10.0, 62.0, Color(0.11, 0.07, 0.09, 0.92), 0.36, 210.0, 12)
	# 도성 성곽 실루엣 (화면 전체: 성벽 + 여장 + 성문)
	var wall_l := view_l - 20.0
	var wall_w := view_w + 40.0
	var wall_top := gy - 74.0
	draw_rect(Rect2(wall_l, wall_top, wall_w, 74.0), Color(0.12, 0.09, 0.10))
	draw_rect(Rect2(wall_l, wall_top, wall_w, 5.0), Color(0.24, 0.18, 0.17))
	draw_rect(Rect2(wall_l, wall_top + 5.0, wall_w, 2.0), Color(1.0, 0.50, 0.20, 0.40))
	for mi in range(int(wall_w / 54.0) + 2):
		draw_rect(Rect2(wall_l + float(mi) * 54.0, wall_top - 10.0, 28.0, 11.0), Color(0.16, 0.12, 0.13))
	# 성문 아치 (안에서 화광이 새어 나온다)
	var gate_x := cam_x + 76.0
	draw_rect(Rect2(gate_x - 34.0, gy - 56.0, 68.0, 56.0), Color(0.06, 0.04, 0.05))
	draw_circle(Vector2(gate_x, gy - 54.0), 34.0, Color(0.06, 0.04, 0.05))
	draw_rect(Rect2(gate_x - 22.0, gy - 46.0, 44.0, 46.0), Color(1.0, 0.50, 0.16, 0.62 + 0.12 * sin(t * 6.0)))
	draw_circle(Vector2(gate_x, gy - 44.0), 22.0, Color(1.0, 0.50, 0.16, 0.62 + 0.12 * sin(t * 6.0)))
	draw_rect(Rect2(gate_x - 6.0, gy - 30.0, 12.0, 30.0), Color(0.16, 0.08, 0.06))
	# 성벽 뒤 도성 집들의 지붕 능선 + 작은 불길
	for hi in range(16):
		var hx := wall_l + 30.0 + float(hi) * 94.0
		var hh := 30.0 + float((hi * 7) % 16)
		draw_colored_polygon(PackedVector2Array([Vector2(hx - 42.0, gy - 70.0), Vector2(hx, gy - 70.0 - hh), Vector2(hx + 42.0, gy - 70.0)]), Color(0.13, 0.09, 0.11))
		if hi % 3 == 1:
			_intro_fire_pillar(hx + 8.0, gy - 72.0 - hh * 0.5, 18.0, 26.0, t, 30 + hi, 0.85)
	# 불타는 궁궐 3동: 본전(왼쪽)·성벽 위 문루(가운데)·오른쪽 전각
	_intro_palace(cam_x - 206.0, gy, 0.96, true, t, false)
	_intro_palace(cam_x + 76.0, gy - 74.0, 0.56, true, t, false)
	_intro_palace(cam_x + 312.0, gy, 0.78, true, t, false)
	# 무너지는 전각 실루엣 (왼쪽 멀리 + 오른쪽)
	_intro_burning_ruin(cam_x - 520.0, gy - 6.0, 170.0, 128.0, t, 1)
	_intro_burning_ruin(cam_x + 530.0, gy - 6.0, 150.0, 112.0, t, 2)
	# 큰 화염 기둥 — 궁궐 지붕·문루·성벽 위
	for fi in range(6):
		var fpx := cam_x - 320.0 + float(fi) * 46.0
		_intro_fire_pillar(fpx, gy - 142.0, 40.0 + float((fi * 5) % 14), 96.0 + float((fi * 13) % 44), t, fi + 40, 0.96)
	for fi in range(3):
		_intro_fire_pillar(cam_x + 26.0 + float(fi) * 48.0, gy - 74.0 - 88.0, 36.0, 84.0 + float(fi * 16), t, fi + 50, 0.95)
	for fi in range(4):
		var fpx2 := cam_x + 236.0 + float(fi) * 44.0
		_intro_fire_pillar(fpx2, gy - 122.0, 36.0 + float((fi * 7) % 12), 74.0 + float((fi * 11) % 30), t, fi + 60, 0.94)
	# 성벽·집 지붕 위 잔불
	for fi in range(8):
		var fpx3 := wall_l + 120.0 + float(fi) * 190.0
		_intro_fire_pillar(fpx3, gy - 76.0, 24.0, 34.0 + float((fi * 9) % 22), t, fi + 70, 0.86)
	# 거대한 연기 기둥 (화염 위로 하늘 끝까지)
	_intro_smoke_column(cam_x - 330.0, gy - 160.0, 82.0, 420.0, t, 11, Color(0.08, 0.05, 0.06), 0.86)
	_intro_smoke_column(cam_x - 190.0, gy - 176.0, 110.0, 480.0, t, 12, Color(0.10, 0.06, 0.07), 0.84)
	_intro_smoke_column(cam_x - 40.0, gy - 168.0, 86.0, 400.0, t, 13, Color(0.08, 0.05, 0.06), 0.80)
	_intro_smoke_column(cam_x + 92.0, gy - 184.0, 96.0, 440.0, t, 14, Color(0.10, 0.06, 0.07), 0.82)
	_intro_smoke_column(cam_x + 290.0, gy - 154.0, 78.0, 380.0, t, 15, Color(0.08, 0.05, 0.06), 0.80)
	_intro_smoke_column(cam_x + 520.0, gy - 130.0, 66.0, 320.0, t, 16, Color(0.08, 0.05, 0.06), 0.76)
	# 하늘 가득 흩날리는 불티
	_intro_embers(cam_x - 620.0, cam_x + 620.0, gy - 80.0, t, 44, 6, 440.0, Color(1.0, 0.78, 0.32), Color(1.0, 0.46, 0.16))
	# 둑길 (성벽 앞)
	draw_rect(Rect2(view_l, gy - 5.0, view_w, 9.0), Color(0.24, 0.16, 0.13))
	draw_rect(Rect2(view_l, gy + 2.0, view_w, maxf(2.0, view_top + view_h - gy)), Color(0.30, 0.20, 0.15))
	draw_rect(Rect2(view_l, gy - 5.0, view_w, 1.5), Color(1.0, 0.50, 0.20, 0.35))
	# 전경 해자 물가 — 화염·불빛 반사
	_intro_water_front(view_l, view_w, gy, t, cam_x - 206.0, TOKEN_HANJI_BOT, cam_x + 76.0, TOKEN_GOLD, TOKEN_NIGHT_BOT.lerp(Color(0.34, 0.10, 0.08), 0.55))
	# 장군(왼쪽, 오른쪽을 향해 서서 어보를 내민다) · 활잡이(오른쪽, 왼쪽을 향해 받는다) — 이 장면의 등장 인물은 둘뿐
	var gen_s := 1.30
	var arc_s := 1.60
	var gen_x := cam_x - 62.0
	var arc_x := cam_x + 62.0
	_intro_sprite_general(gen_x, gy, gen_s, 1.0, t)
	# 내미는 팔
	draw_rect(Rect2(gen_x + 10.0 * gen_s, gy - 30.0 * gen_s, 22.0 * gen_s, 6.0 * gen_s), Color(0.16, 0.54, 0.62))
	draw_rect(Rect2(gen_x + 30.0 * gen_s, gy - 32.0 * gen_s, 6.0 * gen_s, 8.0 * gen_s), Color(0.95, 0.82, 0.68))
	_intro_sprite_archer(arc_x, gy, -1.0, false, arc_s)
	# 어보 전달: 3.4~4.3초 사이 장군 손 → 활잡이 손으로 금빛 호를 그리며 이동
	var hand_p := clampf((el - 3.4) / 0.9, 0.0, 1.0)
	var hold_gx := gen_x + 36.0 * gen_s
	var hold_gy := gy - 34.0 * gen_s
	var hold_ax := arc_x - 14.0 * arc_s
	var hold_ay := gy - 32.0 * arc_s
	var seal_glow := 0.75 + 0.25 * sin(t * 5.0)
	if hand_p <= 0.0:
		_intro_seal_icon(hold_gx, hold_gy, 1.25, seal_glow)
		draw_string(KOREAN_FONT, Vector2(hold_gx - 17.0, hold_gy - 28.0), "어보", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1.0, 0.92, 0.56))
	elif hand_p < 1.0:
		var sx2 := lerpf(hold_gx, hold_ax, hand_p)
		var sy2 := lerpf(hold_gy, hold_ay, hand_p) - sin(hand_p * PI) * 30.0
		_intro_seal_icon(sx2, sy2, 1.32, 1.0)
		draw_string(KOREAN_FONT, Vector2(sx2 - 17.0, sy2 - 30.0), "어보", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1.0, 0.94, 0.62))
	else:
		var settle := clampf((el - 4.3) / 0.4, 0.0, 1.0)
		_intro_seal_icon(hold_ax, hold_ay, 1.25, 0.8 + 0.2 * sin(t * 5.0) + settle * 0.2)
		draw_string(KOREAN_FONT, Vector2(hold_ax - 17.0, hold_ay - 28.0), "어보", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1.0, 0.92, 0.56))
	_draw_nameplate(gen_x, gy - 76.0 * gen_s - 18.0, "장군", Color(0.60, 0.96, 1.0))
	_draw_nameplate(arc_x + 26.0, gy - 50.0 * arc_s - 18.0, "활잡이", Color(1.0, 0.90, 0.62))
	# 장군 대사 — 자막 패널 위가 아니라 화면 안 짧은 말풍선 (핵심 취지)
	var bubble_w := 392.0
	var bubble_x := gen_x - 172.0
	var bubble_y := gy - 76.0 * gen_s - 92.0
	draw_rect(Rect2(bubble_x, bubble_y, bubble_w, 36.0), Color(0.08, 0.06, 0.05, 0.78))
	draw_rect(Rect2(bubble_x, bubble_y, bubble_w, 2.0), Color(0.98, 0.78, 0.36, 0.90))
	draw_string(KOREAN_FONT, Vector2(bubble_x + 16.0, bubble_y + 25.0), "\"이 어보를 세자에게 전해라.\"", HORIZONTAL_ALIGNMENT_LEFT, -1, 19, Color(1.0, 0.94, 0.74))


func _intro_scene_exile_shore(view_l: float, view_top: float, view_w: float, view_h: float, gy: float, cam_x: float, t: float, el: float, prog: float) -> void:
	# 장면 5: 장군은 목숨 걸고 나서고, 활잡이가 겨우 유배 섬의 세자에게 닿는다
	# Sprint 36A-fix: 별·큰 달·구름·먼 본토 화광·바다 물결·바위·표석·소나무·인물 확대(세자 12~14%, 활잡이 10.5~12%)
	_intro_grad(view_l, view_top, view_w, view_h, gy, TOKEN_NIGHT_TOP, TOKEN_NIGHT_BOT.lerp(TOKEN_NIGHT_TOP, 0.55).lerp(TOKEN_HANJI_BOT, 0.10 * clampf(prog * 1.2, 0.0, 1.0)), 30)
	_intro_stars(view_l, view_w, t, 60, Color(0.86, 0.90, 1.0, 0.72), 5)
	_intro_cloud_band(cam_x, 70.0, t, Color(0.08, 0.08, 0.14, 0.44), 5, 7.0, 1.0, 14.0, 6)
	_intro_cloud_band(cam_x, 112.0, t, Color(0.10, 0.11, 0.18, 0.28), 4, 9.0, 0.9, 13.0, 9)
	_intro_cloud_band(cam_x, 158.0, t, Color(0.12, 0.12, 0.20, 0.34), 5, 11.0, 0.8, 11.0, 7)
	_intro_cloud_band(cam_x, 232.0, t, Color(0.16, 0.20, 0.30, 0.24), 5, 14.0, 0.72, 10.0, 8)
	# 달 (큰 달 + 번짐)
	var moon_x5 := cam_x + 250.0
	var moon_y5 := 122.0 + prog * 24.0
	draw_circle(Vector2(moon_x5, moon_y5), 76.0, Color(TOKEN_HANJI_TOP.r, TOKEN_HANJI_TOP.g, TOKEN_HANJI_TOP.b, 0.14))
	draw_circle(Vector2(moon_x5, moon_y5), 48.0, Color(TOKEN_HANJI_TOP.r, TOKEN_HANJI_TOP.g, TOKEN_HANJI_TOP.b, 0.22))
	draw_circle(Vector2(moon_x5, moon_y5), 28.0, Color(TOKEN_HANJI_TOP.r, TOKEN_HANJI_TOP.g, TOKEN_HANJI_TOP.b, 0.92))
	_intro_birds(cam_x + 120.0, 206.0, t, Color(0.06, 0.07, 0.12, 0.70), 3, 5)
	# 먼 산 2겹 (수평선 너머)
	_intro_ridge(cam_x, gy - 88.0, 70.0, Color(0.12, 0.12, 0.20, 0.72), 0.10, 340.0, 13)
	# 수평선 너머 먼 섬 실루엣 2
	draw_colored_polygon(PackedVector2Array([Vector2(cam_x + 330.0, gy - 90.0), Vector2(cam_x + 400.0, gy - 118.0), Vector2(cam_x + 470.0, gy - 104.0), Vector2(cam_x + 540.0, gy - 90.0)]), Color(0.10, 0.12, 0.20, 0.88))
	draw_colored_polygon(PackedVector2Array([Vector2(cam_x - 340.0, gy - 90.0), Vector2(cam_x - 280.0, gy - 110.0), Vector2(cam_x - 220.0, gy - 90.0)]), Color(0.10, 0.12, 0.20, 0.80))
	# 먼 본토(왼쪽 수평선) — 장군이 홀로 맞서는 불빛·연기·깃발
	var land_x := view_l + 110.0
	draw_colored_polygon(PackedVector2Array([Vector2(land_x, gy - 88.0), Vector2(land_x + 90.0, gy - 118.0), Vector2(land_x + 210.0, gy - 104.0), Vector2(land_x + 320.0, gy - 88.0)]), Color(0.15, 0.13, 0.21, 0.94))
	draw_circle(Vector2(land_x + 140.0, gy - 102.0), 66.0, Color(TOKEN_HANJI_BOT.r, TOKEN_HANJI_BOT.g, TOKEN_HANJI_BOT.b, 0.22))
	draw_circle(Vector2(land_x + 180.0, gy - 100.0), 46.0, Color(TOKEN_PURPLE.r, TOKEN_PURPLE.g, TOKEN_PURPLE.b, 0.26))
	_intro_smoke_column(land_x + 140.0, gy - 110.0, 36.0, 120.0, t, 21, Color(0.10, 0.08, 0.12), 0.6)
	# 작은 장군 실루엣 + 청록 깃발 (수평선 위)
	var gsx := land_x + 118.0
	draw_rect(Rect2(gsx - 5.0, gy - 126.0, 10.0, 24.0), Color(0.14, 0.48, 0.56))
	draw_rect(Rect2(gsx - 4.0, gy - 134.0, 8.0, 8.0), Color(0.14, 0.24, 0.30))
	draw_rect(Rect2(gsx + 6.0, gy - 152.0, 3.0, 44.0), Color(0.80, 0.72, 0.52))
	draw_colored_polygon(PackedVector2Array([Vector2(gsx + 9.0, gy - 152.0), Vector2(gsx + 32.0 + sin(t * 5.0) * 3.0, gy - 144.0), Vector2(gsx + 9.0, gy - 134.0)]), Color(TOKEN_GOLD.r, TOKEN_GOLD.g, TOKEN_GOLD.b, 0.96))
	draw_string(KOREAN_FONT, Vector2(maxf(land_x + 124.0, cam_x - 560.0), gy - 160.0), "먼 본토의 장군", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(TOKEN_GOLD.r, TOKEN_GOLD.g, TOKEN_GOLD.b, 0.94))
	# 수평선과 바다
	draw_rect(Rect2(view_l, gy - 90.0, view_w, 3.0), Color(0.86, 0.90, 0.92, 0.26))
	draw_rect(Rect2(view_l, gy - 90.0, view_w, 90.0), Color(0.20, 0.32, 0.42, 0.96))
	for i in range(9):
		var wx := view_l + fmod(float(i * 220) + t * 14.0, view_w)
		draw_rect(Rect2(wx, gy - 78.0 + float(i % 4) * 15.0, 90.0, 3.0), Color(0.80, 0.90, 0.96, 0.18))
	for i in range(4):
		var mfx := view_l + fmod(float(i * 460) + t * 20.0, view_w)
		draw_rect(Rect2(mfx, gy - 110.0 + float(i) * 26.0, 280.0, 10.0), Color(0.86, 0.92, 0.96, 0.10))
	# 달빛·어보 금빛이 바다에 수직으로 반사
	_intro_water_streaks(cam_x + 250.0, gy - 86.0, gy - 4.0, t, TOKEN_HANJI_TOP, 8, 32.0)
	_intro_water_streaks(cam_x - 80.0, gy - 70.0, gy - 6.0, t, TOKEN_GOLD, 6, 24.0)
	# 땅
	draw_rect(Rect2(view_l, gy, view_w, maxf(2.0, view_top + view_h - gy)), Color(0.18, 0.20, 0.16))
	draw_rect(Rect2(view_l, gy - 5.0, view_w, 6.0), Color(0.24, 0.28, 0.22))
	_intro_grass_tufts(view_l, view_w, gy - 4.0, Color(0.14, 0.22, 0.16, 0.9), 36, 5)
	# 바위와 표석, 소나무
	draw_colored_polygon(PackedVector2Array([Vector2(cam_x + 200.0, gy), Vector2(cam_x + 258.0, gy - 76.0), Vector2(cam_x + 340.0, gy)]), Color(0.28, 0.30, 0.32, 0.96))
	draw_colored_polygon(PackedVector2Array([Vector2(cam_x + 238.0, gy - 42.0), Vector2(cam_x + 258.0, gy - 76.0), Vector2(cam_x + 284.0, gy - 40.0)]), Color(0.36, 0.38, 0.40, 0.96))
	draw_rect(Rect2(cam_x + 86.0, gy - 112.0, 36.0, 112.0), Color(0.32, 0.34, 0.36, 0.96))
	draw_rect(Rect2(cam_x + 80.0, gy - 122.0, 48.0, 12.0), Color(0.26, 0.28, 0.30, 0.96))
	draw_rect(Rect2(cam_x + 92.0, gy - 96.0, 24.0, 4.0), Color(0.20, 0.22, 0.24, 0.9))
	draw_rect(Rect2(cam_x + 92.0, gy - 82.0, 24.0, 4.0), Color(0.20, 0.22, 0.24, 0.9))
	_intro_big_pine(cam_x + 400.0, gy, 190.0, Color(0.12, 0.20, 0.18, 0.96), sin(t * 1.2) * 4.0)
	_intro_big_pine(cam_x - 420.0, gy, 165.0, Color(0.12, 0.20, 0.18, 0.96), sin(t * 1.1 + 0.7) * 4.0)
	# 세자는 처음부터 서 있고, 활잡이가 어보를 안고 달려와(0.4~4.0초) 멈춘다 — 키움(세자 92px·활잡이 80px)
	var run2 := clampf((el - 0.4) / 3.6, 0.0, 1.0)
	var ax2 := lerpf(cam_x - 640.0, cam_x - 196.0, _intro_ease_out(run2))
	var run_bob2 := absf(sin(t * 13.0)) * 2.6 * (1.0 if run2 < 0.999 else 0.0)
	var pr_s := 1.40
	var ar_s := 1.60
	_intro_sprite_prince(cam_x - 78.0, gy, pr_s)
	var hand_p := clampf((el - 4.8) / 1.0, 0.0, 1.0)
	_intro_sprite_archer(ax2, gy - run_bob2, 1.0, false, ar_s)
	if hand_p <= 0.0:
		_intro_seal_icon(ax2 - 20.0, gy - 50.0 - run_bob2, 1.15, 0.85 + 0.15 * sin(t * 5.0))
		draw_string(KOREAN_FONT, Vector2(ax2 - 32.0, gy - 80.0 - run_bob2), "어보", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1.0, 0.94, 0.62))
	elif hand_p < 1.0:
		var hx := lerpf(ax2 - 20.0, cam_x - 78.0, hand_p)
		var hy := gy - 50.0 - sin(hand_p * PI) * 34.0
		_intro_seal_icon(hx, hy, 1.2, 1.0)
		draw_string(KOREAN_FONT, Vector2(hx - 17.0, hy - 28.0), "어보", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1.0, 0.94, 0.62))
	else:
		_intro_seal_icon(cam_x - 78.0, gy - 46.0, 1.2, 0.85 + 0.25 * sin(t * 4.0))
		draw_string(KOREAN_FONT, Vector2(cam_x - 95.0, gy - 76.0), "어보", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1.0, 0.94, 0.62))
	_draw_nameplate(cam_x - 78.0, gy - 66.0 * pr_s - 20.0, "어보를 받은 세자" if hand_p >= 1.0 else "유배된 세자", Color(0.78, 0.90, 1.0))
	_draw_nameplate(ax2, gy - 50.0 * ar_s - 18.0, "활잡이 — 어보를 안고 닿다" if hand_p <= 0.0 else "활잡이", Color(1.0, 0.90, 0.62))
	# 전경 물가 — 달빛과 어보의 금빛 반사
	_intro_water_front(view_l, view_w, gy, t, cam_x - 78.0, TOKEN_GOLD, cam_x + 250.0, TOKEN_HANJI_TOP, TOKEN_NIGHT_BOT.lerp(TOKEN_NIGHT_TOP, 0.30))


func _intro_scene_base_enter(view_l: float, view_top: float, view_w: float, view_h: float, gy: float, cam_x: float, t: float, el: float, _prog: float) -> void:
	# 장면 6: 픽셀아트 인게임 화면으로 전환 — 세자·활잡이·목수, 모닥불 점화, 보부상이 남긴 엽전 2닢
	# Sprint 36A-fix: 구름·산 3겹·큰 소나무 배경·목책·모닥불 연기·인물 확대(세자 92px·활잡이 80px·목수/보부상 ~80px)
	_intro_grad(view_l, view_top, view_w, view_h, gy, TOKEN_HANJI_TOP.darkened(0.06), TOKEN_HANJI_BOT, 24)
	# 해 + 광선
	var sun_x6 := cam_x + 268.0
	var sun_y6 := 146.0
	for i in range(6):
		var ang6 := -PI * 0.90 + float(i) * 0.26 + sin(t * 0.4 + float(i)) * 0.012
		var p1_6 := Vector2(sun_x6 + cos(ang6 - 0.04) * 290.0, sun_y6 + sin(ang6 - 0.04) * 290.0)
		var p2_6 := Vector2(sun_x6 + cos(ang6 + 0.04) * 290.0, sun_y6 + sin(ang6 + 0.04) * 290.0)
		draw_colored_polygon(PackedVector2Array([Vector2(sun_x6 + cos(ang6) * 56.0, sun_y6 + sin(ang6) * 56.0), p1_6, p2_6]), Color(TOKEN_GOLD.r, TOKEN_GOLD.g, TOKEN_GOLD.b, 0.06))
	draw_circle(Vector2(sun_x6, sun_y6), 86.0, Color(TOKEN_GOLD.r, TOKEN_GOLD.g, TOKEN_GOLD.b, 0.18))
	draw_circle(Vector2(sun_x6, sun_y6), 40.0, Color(TOKEN_GOLD.r, TOKEN_GOLD.g, TOKEN_GOLD.b, 0.92))
	draw_circle(Vector2(sun_x6, sun_y6), 26.0, TOKEN_GOLD.lerp(Color(1.0, 0.98, 0.92), 0.55))
	# 구름 3겹
	_intro_cloud_band(cam_x, 58.0, t, Color(1.0, 0.96, 0.88, 0.30), 5, 4.0, 1.0, 14.0, 8)
	_intro_cloud_band(cam_x, 132.0, t, Color(1.0, 0.92, 0.80, 0.22), 5, 7.0, 0.8, 11.0, 9)
	_intro_cloud_band(cam_x, 224.0, t, Color(1.0, 0.88, 0.74, 0.15), 4, 10.0, 0.66, 9.0, 10)
	_intro_birds(cam_x - 160.0, 180.0, t, Color(0.24, 0.22, 0.24, 0.55), 4, 6)
	# 먼 능선 3겹 (픽셀 계단 실루엣 + 부드러운 능선)
	_intro_ridge(cam_x, gy - 36.0, 150.0, Color(0.36, 0.36, 0.40, 0.62), 0.10, 380.0, 14)
	_intro_ridge(cam_x, gy - 24.0, 100.0, Color(0.28, 0.28, 0.32, 0.76), 0.22, 300.0, 15)
	for i in range(-6, 7):
		var sx0 := cam_x + float(i) * 220.0 - fmod(cam_x * 0.2, 220.0)
		var hh0 := 54.0 + float(abs(i * 7) % 30)
		draw_rect(Rect2(sx0 - 110.0, gy - 34.0 - hh0, 220.0, hh0), Color(0.24, 0.26, 0.32, 0.66))
	_intro_mist(view_l, view_w, gy - 78.0, Color(1.0, 0.94, 0.86, 0.12), t, 5, 4)
	# 중경 소나무 (큰 소나무 + 픽셀 소나무)
	for i in range(9):
		var px_t := cam_x - 780.0 + float(i) * 196.0 - fmod(cam_x * 0.5, 196.0)
		draw_rect(Rect2(px_t, gy - 58.0, 10.0, 58.0), Color(0.14, 0.20, 0.16))
		draw_rect(Rect2(px_t - 22.0, gy - 94.0, 54.0, 26.0), Color(0.16, 0.28, 0.20))
		draw_rect(Rect2(px_t - 12.0, gy - 116.0, 34.0, 24.0), Color(0.18, 0.32, 0.22))
	_intro_big_pine(cam_x - 420.0, gy, 190.0, Color(0.14, 0.25, 0.20, 0.95), sin(t * 1.2) * 4.0)
	_intro_big_pine(cam_x + 470.0, gy, 210.0, Color(0.13, 0.24, 0.19, 0.95), sin(t * 1.1 + 0.8) * 4.0)
	# 지면 (픽셀 타일)
	draw_rect(Rect2(view_l, gy - 6.0, view_w, 6.0), Color(0.34, 0.48, 0.28))
	draw_rect(Rect2(view_l, gy, view_w, 18.0), Color(0.30, 0.24, 0.16))
	draw_rect(Rect2(view_l, gy + 18.0, view_w, maxf(2.0, view_top + view_h - gy - 18.0)), Color(0.20, 0.16, 0.12))
	_intro_grass_tufts(view_l, view_w, gy - 4.0, Color(0.24, 0.38, 0.22, 0.9), 44, 6)
	# 목책 (픽셀)
	for px2 in [-268.0, 286.0]:
		for k in range(5):
			draw_rect(Rect2(cam_x + px2 + float(k) * 14.0, gy - 46.0, 8.0, 46.0), Color(0.30, 0.22, 0.14, 0.92))
		draw_rect(Rect2(cam_x + px2 - 6.0, gy - 32.0, 80.0, 5.0), Color(0.38, 0.28, 0.18, 0.92))
	# 천막/초소 실루엣 (오른쪽 멀리)
	draw_colored_polygon(PackedVector2Array([Vector2(cam_x + 400.0, gy - 6.0), Vector2(cam_x + 448.0, gy - 66.0), Vector2(cam_x + 496.0, gy - 6.0)]), Color(0.34, 0.26, 0.20, 0.92))
	draw_rect(Rect2(cam_x + 444.0, gy - 70.0, 4.0, 30.0), Color(0.24, 0.18, 0.14))
	# 본진 모닥불: 1.5초부터 불이 붙는다
	var cxp := cam_x + 26.0
	var ign := clampf((el - 1.5) / 0.9, 0.0, 1.0)
	draw_rect(Rect2(cxp - 20.0, gy - 24.0, 40.0, 24.0), Color(0.36, 0.24, 0.14))
	draw_rect(Rect2(cxp - 30.0, gy - 8.0, 60.0, 8.0), Color(0.24, 0.16, 0.10))
	if ign > 0.0:
		var flame_h4 := 52.0 * ign
		_intro_fire_pillar(cxp, gy - 18.0, 34.0, flame_h4, t, 80, 0.96)
		draw_circle(Vector2(cxp, gy - 34.0), 78.0 + 34.0 * ign + 3.0 * sin(t * 8.0), Color(1.0, 0.62, 0.24, 0.16 * ign))
		for si in range(8):
			var sp := fmod(t * 0.6 + float(si) * 0.13, 1.0)
			draw_rect(Rect2(cxp + sin(t * 3.0 + float(si)) * 16.0, gy - 40.0 - sp * 84.0 * ign, 3.0, 3.0), Color(1.0, 0.78, 0.34, (1.0 - sp) * 0.85 * ign))
		_intro_smoke_column(cxp, gy - 78.0, 26.0, 130.0, t, 22, Color(0.32, 0.28, 0.26), 0.36 * ign)
	# 세자·활잡이가 걸어 들어와(0.4~3.4초) 모닥불 곁에 선다 — 확대
	var walk4 := _intro_ease_out(clampf((el - 0.4) / 3.0, 0.0, 1.0))
	var prx4 := lerpf(cam_x - 490.0, cam_x - 40.0, walk4)
	var arx4 := lerpf(cam_x - 590.0, cam_x - 128.0, walk4)
	var walk_bob4 := absf(sin(t * 12.0)) * 1.8 * (1.0 if walk4 < 0.999 else 0.0)
	var pr_s6 := 1.40
	var ar_s6 := 1.60
	_intro_sprite_prince(prx4, gy - walk_bob4, pr_s6)
	_intro_sprite_archer(arx4, gy - walk_bob4, 1.0, false, ar_s6)
	# 목수 (도끼질 리듬) — 확대 82px
	var bx4 := cam_x + 112.0
	var ham := sin(t * 7.0) * 0.5 + 0.5
	var bs := 1.78
	draw_rect(Rect2(bx4 - 15.0 * bs, gy - 3.0, 30.0 * bs, 3.0), Color(0.05, 0.05, 0.05, 0.30))
	draw_rect(Rect2(bx4, gy - 38.0 * bs, 16.0 * bs, 38.0 * bs), Color(0.46, 0.34, 0.20))
	draw_rect(Rect2(bx4, gy - 38.0 * bs, 5.0 * bs, 38.0 * bs), Color(0.34, 0.24, 0.14))
	draw_rect(Rect2(bx4 + 2.0 * bs, gy - 50.0 * bs, 12.0 * bs, 12.0 * bs), Color(0.95, 0.82, 0.68))
	draw_rect(Rect2(bx4 + 8.0 * bs, gy - 52.0 * bs, 22.0 * bs, 4.0 * bs), Color(0.18, 0.16, 0.14))
	draw_line(Vector2(bx4 + 22.0 * bs, gy - 40.0 * bs), Vector2(bx4 + 30.0 * bs + ham * 8.0 * bs, gy - 6.0 * bs - ham * 12.0 * bs), Color(0.50, 0.36, 0.20), 3.0)
	draw_rect(Rect2(bx4 + 26.0 * bs + ham * 8.0 * bs, gy - 14.0 * bs - ham * 14.0 * bs, 12.0 * bs, 8.0 * bs), Color(0.68, 0.70, 0.74))
	# 보부상이 남기고 간 봇짐과 엽전 2닢 (금빛 포인트) — 확대
	var pdx4 := cam_x + 220.0
	var ps := 1.55
	draw_rect(Rect2(pdx4 - 10.0 * ps, gy - 34.0 * ps, 20.0 * ps, 26.0 * ps), Color(0.54, 0.30, 0.60))
	draw_rect(Rect2(pdx4 - 10.0 * ps, gy - 34.0 * ps, 6.0 * ps, 26.0 * ps), Color(0.40, 0.22, 0.46))
	draw_rect(Rect2(pdx4 - 6.0 * ps, gy - 44.0 * ps, 12.0 * ps, 10.0 * ps), Color(0.96, 0.82, 0.68))
	draw_rect(Rect2(pdx4 - 12.0 * ps, gy - 50.0 * ps, 24.0 * ps, 6.0 * ps), Color(0.18, 0.18, 0.22))
	draw_rect(Rect2(pdx4 + 9.0 * ps, gy - 32.0 * ps, 16.0 * ps, 18.0 * ps), Color(0.96, 0.78, 0.24))
	draw_rect(Rect2(pdx4 + 9.0 * ps, gy - 32.0 * ps, 5.0 * ps, 18.0 * ps), Color(0.78, 0.60, 0.16))
	for ci in range(2):
		var cxp2 := pdx4 - 22.0 - float(ci) * 14.0
		draw_circle(Vector2(cxp2, gy - 8.0), 11.0, Color(0.98, 0.80, 0.24))
		draw_circle(Vector2(cxp2, gy - 8.0), 9.5, Color(1.0, 0.88, 0.40, 0.9 * clampf((el - 3.4 - float(ci) * 0.3) / 0.5, 0.0, 1.0)))
		draw_rect(Rect2(cxp2 - 2.6, gy - 10.6, 5.2, 5.2), Color(0.22, 0.16, 0.10, 0.95))
	_draw_nameplate(pdx4 + 10.0, gy - 50.0 * ps - 16.0, "보부상의 봇짐 · 엽전 2닢", Color(1.0, 0.86, 1.0))
	_draw_nameplate(arx4, gy - 50.0 * ar_s6 - 16.0, "활잡이 1", Color(1.0, 0.90, 0.62))
	_draw_nameplate(bx4 + 6.0, gy - 52.0 * bs - 16.0, "목수 1", Color(0.92, 0.86, 0.66))
	_draw_nameplate(prx4, gy - 66.0 * pr_s6 - 20.0, "세자 — 어보를 받아 들다", Color(0.78, 0.90, 1.0))
	# 전경 물가 — 모닥불·보부상 등불 금빛 반사
	_intro_water_front(view_l, view_w, gy, t, cxp, TOKEN_GOLD, cam_x - 40.0, TOKEN_HANJI_BOT, TOKEN_NIGHT_BOT.lerp(TOKEN_NIGHT_TOP, 0.30))


func _intro_dark_frame(cam_x: float) -> void:
	# Sprint 36A (v4 ⑤ 전경 어두운 프레임) — 화면 가장자리 어두운 남색 비네트. 토큰 밖 색 없이 남색 토큰 파생.
	var c := TOKEN_NIGHT_BOT
	var sl := cam_x - 700.0
	var sr := cam_x + 700.0
	for i in range(4):
		var w := 18.0 + float(i) * 15.0
		var a := 0.16 - float(i) * 0.03
		draw_rect(Rect2(sl, -40.0, w, 860.0), Color(c.r, c.g, c.b, a))
		draw_rect(Rect2(sr - w, -40.0, w, 860.0), Color(c.r, c.g, c.b, a))
	for i in range(3):
		var h := 10.0 + float(i) * 9.0
		draw_rect(Rect2(sl, -40.0, 1400.0, h), Color(c.r, c.g, c.b, 0.18 - float(i) * 0.05))
	draw_rect(Rect2(sl, 704.0, 1400.0, 80.0), Color(c.r, c.g, c.b, 0.35))


func _draw_intro_scene() -> void:
	# Sprint 32 (40번): 스토리 인트로 6장면 — 세자가 왜 유배됐는지부터
	#  1 평화 궁궐 → 2 반란·유배 → 3 찬탈자·도깨비·귀문 → 4 장군이 어보를 맡김 → 5 장군 출정·활잡이 도착 → 6 픽셀아트 인게임
	#  앞 5장면은 월페이퍼식 정지 일러스트 톤, 6장면은 인게임 픽셀아트 화면으로 전환.
	#  Sprint 36A: 하단 패널 확대(상단 y=496)에 맞춰 지면선을 INTRO_GROUND_Y(444)로 올려 인물·등불·수면 반사가 패널에 가리지 않는다.
	var step := get_intro_current_step()
	var scene := str(step.get("scene", "peaceful_palace"))
	var gy := INTRO_GROUND_Y
	var t := intro_time
	var el := intro_step_elapsed
	var st := get_intro_stage_state()
	var prog := float(st.get("prog", 0.0))
	var base_cam: float = cam.position.x if cam != null else king_x
	var cam_x := base_cam + float(st.get("cam_pan", 0.0))
	var cover := get_intro_cover_span(base_cam, cam_x)
	var view_l := cover.x
	var view_w := cover.y
	var tone_v := get_intro_vertical_cover(get_visible_world_y_span(140.0))
	var view_top := tone_v.x
	var view_h := tone_v.y
	match scene:
		"peaceful_palace":
			_intro_scene_peaceful_palace(view_l, view_top, view_w, view_h, gy, cam_x, t, el, prog)
		"rebellion_exile":
			_intro_scene_rebellion_exile(view_l, view_top, view_w, view_h, gy, cam_x, t, el, prog)
		"hanyang_ruins":
			_intro_scene_hanyang_ruins(view_l, view_top, view_w, view_h, gy, cam_x, t, el, prog)
		"general_seal":
			_intro_scene_general_seal(view_l, view_top, view_w, view_h, gy, cam_x, t, el, prog)
		"exile_shore":
			_intro_scene_exile_shore(view_l, view_top, view_w, view_h, gy, cam_x, t, el, prog)
		_:
			_intro_scene_base_enter(view_l, view_top, view_w, view_h, gy, cam_x, t, el, prog)
	# Sprint 36A: ⑤ 전경 어두운 프레임(가장자리 비네트)
	_intro_dark_frame(cam_x)
	# ------ 장면 진행 점 (6개) ------
	var steps := get_intro_steps()
	for i in range(steps.size()):
		var dx := cam_x - float(steps.size() - 1) * 14.0 + float(i) * 28.0
		var dc := Color(TOKEN_GOLD.r, TOKEN_GOLD.g, TOKEN_GOLD.b, 0.95) if i == intro_step_index else Color(0.70, 0.74, 0.80, 0.45)
		draw_circle(Vector2(dx, 64.0), 6.0 if i == intro_step_index else 4.5, dc)
	# ------ 페이드 인/아웃 (장면 전환을 부드럽게) ------
	var fade_a := float(st.get("fade", 0.0))
	if fade_a > 0.005:
		draw_rect(Rect2(view_l, view_top, view_w, view_h), Color(0.02, 0.02, 0.03, fade_a))


func _s31_gfx_cfg() -> Dictionary:
	var g: Variant = balance.data.get("gfx_s31", {})
	return g if g is Dictionary else {}


func _s31_phase_key() -> String:
	match phase:
		Phase.DUSK_WARNING:
			return "dusk"
		Phase.NIGHT:
			return "night"
		Phase.DAWN_SUMMARY:
			return "dawn"
	return "day"


func _s31_phase_mute() -> float:
	# Sprint 31 (39번): 단계별 바탕 mute 강도 (낮 0.20 · 해질녘 0.14 · 밤 0.06 · 새벽 0.12)
	var m: Variant = _s31_gfx_cfg().get("mute", {})
	if m is Dictionary:
		return float((m as Dictionary).get(_s31_phase_key(), 0.16))
	return 0.16


func _s31_static_dim() -> float:
	# Sprint 31 (39번): 정적 구조물(단청·처마 금빛)의 시간대 감광 — 낮 1.0 · 해질녘/새벽 0.78 · 밤 0.55
	match phase:
		Phase.NIGHT:
			return 0.55
		Phase.DUSK_WARNING, Phase.DAWN_SUMMARY:
			return 0.78
	return 1.0


func _s31_accent(key: String, fallback: Color = Color(1.0, 0.84, 0.36)) -> Color:
	var v: Variant = _s31_gfx_cfg().get(key, [])
	if v is Array and (v as Array).size() >= 3:
		var a: Array = v
		return Color(float(a[0]), float(a[1]), float(a[2]))
	return fallback


func _s31_dancheong() -> Array:
	# 단청 4색(청록·쪽빛·주홍·금) — balance gfx_s31.dancheong
	var d: Variant = _s31_gfx_cfg().get("dancheong", [])
	var out: Array = []
	if d is Array:
		for c in d:
			if c is Array and (c as Array).size() >= 3:
				out.append(Color(float(c[0]), float(c[1]), float(c[2])))
	if out.is_empty():
		out = [Color(0.14, 0.46, 0.36), Color(0.18, 0.34, 0.56), Color(0.66, 0.22, 0.16), Color(0.90, 0.74, 0.32)]
	return out


func _draw_dancheong_eave(x_left: float, y: float, width: float, dim: float = 1.0) -> void:
	# Sprint 31 (39번): 한옥 처마 단청 띠 — 청록·쪽빛·주홍·금 4색 교차 마루 밑 장식(가로 width, 높이 5px) + 금빛 처마선.
	#  정적 구조물(본진·사당·궁궐문·성루)에만 그려 개체 수 비용 없이 조선 건축의 포인트 컬러를 만든다.
	if width <= 8.0:
		return
	var cols := _s31_dancheong()
	var n := maxi(4, int(width / 12.0))
	var seg := width / float(n)
	for i in range(n):
		var c: Color = cols[i % cols.size()]
		draw_rect(Rect2(x_left + float(i) * seg, y, seg + 0.4, 5.0), Color(c.r * dim, c.g * dim, c.b * dim, 0.95))
	draw_rect(Rect2(x_left - 1.0, y - 1.5, width + 2.0, 1.6), Color(0.94 * dim, 0.80 * dim, 0.38 * dim, 0.92))


func _draw_s31_far_hanok(cam_x: float, horizon_y: float, mtn_mid: Color) -> void:
	# Sprint 31 (39번): 수평선 너머 멀리 보이는 한옥 처마 실루엣 3채 (파라랙스 0.07 · 저비용)
	var dim := 0.55 if phase == Phase.NIGHT else (0.82 if phase == Phase.DUSK_WARNING or phase == Phase.DAWN_SUMMARY else 1.0)
	var body := Color(mtn_mid.r * dim, mtn_mid.g * dim, mtn_mid.b * dim, 0.78)
	var roof := body.darkened(0.22)
	var yb := horizon_y + 6.0
	for i in range(3):
		var hx := cam_x - 560.0 + float(i) * 480.0 + fmod(cam_x * 0.07, 190.0)
		if hx < cam_x - 1000.0 or hx > cam_x + 1000.0:
			continue
		draw_rect(Rect2(hx - 30.0, yb - 15.0, 60.0, 15.0), body)
		draw_colored_polygon(PackedVector2Array([Vector2(hx - 46.0, yb - 15.0), Vector2(hx - 30.0, yb - 25.0), Vector2(hx + 30.0, yb - 25.0), Vector2(hx + 46.0, yb - 15.0)]), roof)
		draw_rect(Rect2(hx - 27.0, yb - 28.0, 54.0, 3.0), roof.darkened(0.12))


func _draw_s31_horizon_haze(cam_x: float, view_l: float, view_w: float, sky_bot: Color, mtn_mid: Color) -> void:
	# Sprint 31 (39번): 원경 한옥 + 섬별 수평선 안개 띠(3겹) — 유배도·단풍 섬·강화도·한양 모두 같은 규칙으로 적용
	var cfg := _s31_gfx_cfg()
	var bp := _get_bg_profile()
	var style := str(bp.get("style", "misty_exile"))
	if style != "hanyang_ruins":
		_draw_s31_far_hanok(cam_x, ground_y - 84.0, mtn_mid)
	var by_isl: Variant = cfg.get("fog_alpha_by_island", {})
	var base_a := 0.10
	if by_isl is Dictionary:
		base_a = float((by_isl as Dictionary).get(style, 0.10))
	match phase:
		Phase.NIGHT:
			base_a *= 0.55
		Phase.DUSK_WARNING:
			base_a *= 1.15
		Phase.DAWN_SUMMARY:
			base_a *= 1.20
	var bands := int(cfg.get("fog_bands", 3))
	var fog_c := Color(minf(1.0, sky_bot.r * 1.08), minf(1.0, sky_bot.g * 1.06), minf(1.0, sky_bot.b * 1.04), 1.0)
	for i in range(bands):
		var w := 420.0 + float(i) * 130.0
		var fx := view_l + fmod(float(i * 530) + anim_time * (5.0 + float(i) * 2.5), view_w + w) - w
		var fy := ground_y - 98.0 + float(i) * 15.0
		var a_i := base_a * (1.0 - float(i) * 0.22)
		draw_rect(Rect2(fx, fy, w, 16.0), Color(fog_c.r, fog_c.g, fog_c.b, a_i))
		draw_rect(Rect2(fx + w * 0.2, fy - 8.0, w * 0.55, 10.0), Color(fog_c.r, fog_c.g, fog_c.b, a_i * 0.55))


func _draw_s31_environment_fx(season_idx: int, winter: bool, cam_x: float, view_l: float, view_w: float) -> void:
	# Sprint 31 (39번): 환경 애니메이션 — ① 떠다니는 빛 입자(단계별 색) ② 바람결 ③ 본진 모닥불 불티(밤·해질녘)/연기(낮)
	var cfg := _s31_gfx_cfg()
	var pk := _s31_phase_key()
	var motes_cfg: Variant = cfg.get("motes_per_phase", {})
	var motes := 10
	if motes_cfg is Dictionary:
		motes = int((motes_cfg as Dictionary).get(pk, 10))
	var mote_col := Color(1.0, 0.92, 0.72, 0.46)
	match phase:
		Phase.DUSK_WARNING:
			mote_col = Color(1.0, 0.66, 0.38, 0.52)
		Phase.NIGHT:
			mote_col = Color(0.74, 0.88, 1.0, 0.42)
		Phase.DAWN_SUMMARY:
			mote_col = Color(1.0, 0.82, 0.78, 0.48)
	for i in range(motes):
		var mx := view_l + fmod(float(i * 173 + 37) + anim_time * (6.0 + float(i % 3) * 3.0) + sin(anim_time * 0.6 + float(i)) * 30.0, view_w)
		var rise := fmod(float((i * 97) % 260) + anim_time * (4.0 + float(i % 2) * 2.0), 240.0)
		var my := ground_y - 24.0 - rise + sin(anim_time * 0.5 + float(i) * 1.1) * 10.0
		var tw := 0.45 + 0.55 * absf(sin(anim_time * 1.8 + float(i) * 1.3))
		draw_rect(Rect2(mx, my, 3.0, 3.0), Color(mote_col.r, mote_col.g, mote_col.b, mote_col.a * tw))
	# 바람결 — 가늘고 옅은 흰 줄 3개가 천천히 흘러간다
	var streaks := int(cfg.get("wind_streaks", 3))
	var wa := 0.055 if phase == Phase.DAY else 0.07
	for i in range(streaks):
		var sx := view_l + fmod(float(i * 470) + anim_time * (16.0 + float(i) * 5.0), view_w + 220.0) - 220.0
		var sy := 150.0 + float(i) * 52.0 + sin(anim_time * 0.4 + float(i)) * 10.0
		draw_rect(Rect2(sx, sy, 130.0, 2.0), Color(1.0, 1.0, 1.0, wa))
	# 본진 모닥불: 밤·해질녘엔 불티가 위로, 낮엔 옅은 연기 두 줄기
	var tx := float(town_center.get("x", 0.0))
	if tx >= view_l - 140.0 and tx <= view_l + view_w + 140.0:
		if phase == Phase.NIGHT or phase == Phase.DUSK_WARNING:
			var embers := int(cfg.get("ember_count", 6))
			for i in range(embers):
				var ep := fmod(anim_time * 0.7 + float(i) * 0.17, 1.0)
				var ex := tx + sin(anim_time * 3.0 + float(i) * 1.7) * 12.0 + float(i % 3 - 1) * 5.0
				var ey := ground_y - 34.0 - ep * 70.0
				draw_rect(Rect2(ex, ey, 2.5, 2.5), Color(1.0, 0.70, 0.30, (1.0 - ep) * 0.85))
		else:
			var wisps := int(cfg.get("smoke_wisps", 2))
			for i in range(wisps):
				var sp := fmod(anim_time * 0.22 + float(i) * 0.5, 1.0)
				var sx2 := tx + sin(anim_time * 0.9 + float(i) * 2.0) * 12.0 + float(i) * 6.0
				var sy2 := ground_y - 44.0 - sp * 76.0
				draw_rect(Rect2(sx2 - 8.0 - sp * 6.0, sy2, 20.0 + sp * 14.0, 5.0), Color(0.86, 0.88, 0.90, (1.0 - sp) * 0.13))


func _draw_accent_glows(cam_x: float) -> void:
	# Sprint 30 (31번): 포인트 컬러 — 큰 귀문·작은 귀문의 보랏빛 호흡 글로우 (화면 밖은 건너뜀)
	var view_l := cam_x - 780.0
	var view_r := cam_x + 780.0
	var pulse := 0.5 + 0.5 * sin(anim_time * 1.7)
	for p in portals:
		var px := float(p["x"])
		if px < view_l - 160.0 or px > view_r + 160.0:
			continue
		var destroyed := bool(p.get("destroyed", false))
		var col := Color(0.42, 0.22, 0.66) if not destroyed else Color(0.30, 0.30, 0.34)
		var a := (0.16 + 0.06 * pulse) if not destroyed else 0.07
		if phase == Phase.NIGHT and not destroyed:
			a = 0.26 + 0.08 * pulse
		draw_circle(Vector2(px, ground_y - 86.0), 92.0 + 6.0 * pulse, Color(col.r, col.g, col.b, a * 0.55))
		draw_circle(Vector2(px, ground_y - 86.0), 56.0 + 4.0 * pulse, Color(col.r, col.g, col.b, a))
	for g in small_gates:
		if bool(g.get("destroyed", false)):
			continue
		var gx := float(g["x"])
		if gx < view_l - 120.0 or gx > view_r + 120.0:
			continue
		var ga := 0.18 + 0.05 * sin(anim_time * 2.1 + gx * 0.01)
		if phase == Phase.NIGHT:
			ga = 0.28 + 0.07 * sin(anim_time * 2.1 + gx * 0.01)
		draw_circle(Vector2(gx, ground_y - 60.0), 62.0, Color(0.44, 0.24, 0.68, ga * 0.6))
		draw_circle(Vector2(gx, ground_y - 60.0), 36.0, Color(0.52, 0.30, 0.76, ga))
	_draw_night_light_pools(cam_x)


func _draw_drifting_fog(cam_x: float) -> void:
	# Sprint 30 (31번): 중경 위로 아주 옅은 안개가 느리게 흘러간다 (3겹 · 저비용)
	var view_l := cam_x - 780.0
	var view_w := 1560.0
	var base_a := 0.055
	if phase == Phase.NIGHT:
		base_a = 0.045
	elif phase == Phase.DUSK_WARNING:
		base_a = 0.075
	for i in range(3):
		var w := 520.0 + float(i) * 90.0
		var fx := view_l + fmod(float(i * 620) + anim_time * (10.0 + float(i) * 4.0), view_w + w) - w
		var fy := ground_y - 110.0 + float(i) * 26.0
		draw_rect(Rect2(fx, fy, w, 22.0), Color(0.88, 0.92, 0.96, base_a))
		draw_rect(Rect2(fx + w * 0.18, fy - 12.0, w * 0.6, 14.0), Color(0.88, 0.92, 0.96, base_a * 0.7))


func _draw_foreground_reeds(season_idx: int, winter: bool, cam_x: float) -> void:
	if _bg_v2_on():
		var cam_v2: float = cam.position.x if cam != null else king_x
		var half_v2 := get_visible_world_half_width(60.0)
		_draw_bg_v2_reeds(cam_v2, cam_v2 - half_v2, cam_v2 + half_v2)
		return
	# Sprint 30 (31번): 전경 갈대/풀 실루엣 — 잔잔한 바람에 흔들리며 화면 앞쪽 깊이감을 만든다 (화면 안만)
	var view_l := cam_x - 780.0
	var w := 1560.0
	var base_y := 722.0
	var blade_col := Color(0.11, 0.17, 0.13, 0.94)
	if winter:
		blade_col = Color(0.58, 0.64, 0.70, 0.90)
	elif season_idx == 2:
		blade_col = Color(0.34, 0.24, 0.14, 0.94)
	if phase == Phase.NIGHT:
		blade_col = blade_col.lerp(Color(0.03, 0.05, 0.09), 0.62)
	elif phase == Phase.DUSK_WARNING:
		blade_col = blade_col.lerp(Color(0.22, 0.13, 0.17), 0.38)
	var n := 34
	for i in range(n):
		var bx := view_l + fmod(float(i) * 173.0 + 71.0, w)
		if bx < view_l - 24.0 or bx > view_l + w + 24.0:
			continue
		var h := 22.0 + float((i * 29) % 30)
		var sway := sin(anim_time * 1.5 + float(i) * 0.7) * (4.0 + float(i % 3) * 2.5)
		draw_colored_polygon(PackedVector2Array([
			Vector2(bx - 3.0, base_y), Vector2(bx + sway, base_y - h), Vector2(bx + 3.0, base_y),
		]), blade_col)
		if i % 3 == 0:
			var h2 := h * 0.7
			var sway2 := sin(anim_time * 1.5 + float(i) * 0.7 + 1.1) * (3.5 + float(i % 2) * 2.0)
			draw_colored_polygon(PackedVector2Array([
				Vector2(bx + 7.0, base_y), Vector2(bx + 7.0 + sway2, base_y - h2), Vector2(bx + 11.0, base_y),
			]), Color(blade_col.r, blade_col.g, blade_col.b, blade_col.a * 0.82))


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
	# Sprint 33 가독성: 접지 그림자 + 외곽선 + 지붕/벽/문 명암 분리 + 처마·용마루 림라이트
	if tier >= 2:
		_draw_char_shadow(tx, 66.0, gy, 4.0)
		# stone base (위 밝은 단 + 아래 그늘)
		draw_rect(Rect2(tx - 60.0, gy - 14.0, 120.0, 14.0), Color(0.34, 0.34, 0.40))
		draw_rect(Rect2(tx - 60.0, gy - 14.0, 120.0, 3.0), Color(0.62, 0.62, 0.68))
		draw_rect(Rect2(tx - 60.0, gy - 4.0, 120.0, 4.0), Color(0.20, 0.20, 0.26))
		# pillars (짙은 붉은 기둥 + 밝은 모서리) + wall panels (밝은 회벽 + 아래 그늘)
		for px in [-46.0, -18.0, 18.0, 46.0]:
			draw_rect(Rect2(tx + px - 4.0, gy - 82.0, 8.0, 68.0), Color(0.54, 0.16, 0.14))
			draw_rect(Rect2(tx + px - 4.0, gy - 82.0, 2.0, 68.0), Color(0.74, 0.30, 0.22))
		draw_rect(Rect2(tx - 44.0, gy - 78.0, 34.0, 64.0), Color(0.42, 0.36, 0.30))
		draw_rect(Rect2(tx + 10.0, gy - 78.0, 34.0, 64.0), Color(0.42, 0.36, 0.30))
		draw_rect(Rect2(tx - 44.0, gy - 56.0, 34.0, 42.0), Color(0.30, 0.25, 0.21))
		draw_rect(Rect2(tx + 10.0, gy - 56.0, 34.0, 42.0), Color(0.30, 0.25, 0.21))
		# 처마 그늘 (지붕 아래 띠)
		draw_rect(Rect2(tx - 44.0, gy - 82.0, 88.0, 5.0), Color(0.05, 0.05, 0.09, 0.52))
		# lit windows
		var win_col := Color(1.0, 0.82, 0.44) if (phase == Phase.NIGHT or phase == Phase.DAWN_SUMMARY) else Color(0.86, 0.72, 0.46)
		draw_rect(Rect2(tx - 36.0, gy - 68.0, 16.0, 17.0), Color(0.14, 0.10, 0.08))
		draw_rect(Rect2(tx - 35.0, gy - 67.0, 14.0, 15.0), win_col)
		draw_rect(Rect2(tx + 20.0, gy - 68.0, 16.0, 17.0), Color(0.14, 0.10, 0.08))
		draw_rect(Rect2(tx + 21.0, gy - 67.0, 14.0, 15.0), win_col)
		# gate door: 어두운 문 + 금빛 문틀 (벽과 분리)
		draw_rect(Rect2(tx - 10.0, gy - 46.0, 20.0, 32.0), Color(0.94, 0.80, 0.36))
		draw_rect(Rect2(tx - 8.0, gy - 44.0, 16.0, 30.0), Color(0.12, 0.07, 0.07))
		draw_rect(Rect2(tx - 8.0, gy - 44.0, 16.0, 2.4), Color(0.24, 0.14, 0.12))
		draw_circle(Vector2(tx + 4.0, gy - 29.0), 1.8, Color(0.96, 0.82, 0.38))
		# tiled roof: 아래(짙음) → 위(밝음) 3단 + 용마루 하이라이트
		draw_rect(Rect2(tx - 72.0, gy - 96.0, 144.0, 14.0), Color(0.10, 0.13, 0.22))
		draw_rect(Rect2(tx - 60.0, gy - 106.0, 120.0, 12.0), Color(0.16, 0.20, 0.31))
		draw_rect(Rect2(tx - 42.0, gy - 114.0, 84.0, 10.0), Color(0.24, 0.29, 0.42))
		draw_rect(Rect2(tx - 42.0, gy - 114.0, 84.0, 2.2), Color(0.50, 0.56, 0.70))
		draw_rect(Rect2(tx - 72.0, gy - 84.0, 144.0, 2.2), Color(0.04, 0.05, 0.09, 0.65))
		draw_rect(Rect2(tx - 78.0, gy - 100.0, 10.0, 6.0), Color(0.14, 0.17, 0.26))
		draw_rect(Rect2(tx + 68.0, gy - 100.0, 10.0, 6.0), Color(0.14, 0.17, 0.26))
		# Sprint 31 (39번): 처마 단청 띠 + 금빛 치미(용마루 끝 장식) — 한옥 본진의 포인트 컬러
		var tc_dim := _s31_static_dim()
		_draw_dancheong_eave(tx - 58.0, gy - 83.0, 116.0, tc_dim)
		draw_rect(Rect2(tx - 82.0, gy - 105.0, 6.0, 5.0), Color(0.94 * tc_dim, 0.78 * tc_dim, 0.34 * tc_dim, 0.95))
		draw_rect(Rect2(tx + 76.0, gy - 105.0, 6.0, 5.0), Color(0.94 * tc_dim, 0.78 * tc_dim, 0.34 * tc_dim, 0.95))
		_draw_char_rim(tx, gy - 114.4, 42.0)
		if tier >= 3:
			# second storey: 벽 밝음 + 기둥 붉음 + 지붕 3단
			draw_rect(Rect2(tx - 46.0, gy - 140.0, 92.0, 28.0), Color(0.50, 0.22, 0.18))
			draw_rect(Rect2(tx - 46.0, gy - 140.0, 8.0, 28.0), Color(0.64, 0.24, 0.18))
			draw_rect(Rect2(tx + 38.0, gy - 140.0, 8.0, 28.0), Color(0.64, 0.24, 0.18))
			draw_rect(Rect2(tx - 30.0, gy - 134.0, 16.0, 14.0), win_col)
			draw_rect(Rect2(tx + 14.0, gy - 134.0, 16.0, 14.0), win_col)
			draw_rect(Rect2(tx - 62.0, gy - 154.0, 124.0, 14.0), Color(0.10, 0.13, 0.22))
			draw_rect(Rect2(tx - 46.0, gy - 166.0, 92.0, 13.0), Color(0.16, 0.20, 0.31))
			draw_rect(Rect2(tx - 30.0, gy - 176.0, 60.0, 11.0), Color(0.24, 0.29, 0.42))
			draw_rect(Rect2(tx - 30.0, gy - 176.0, 60.0, 2.2), Color(0.50, 0.56, 0.70))
			draw_rect(Rect2(tx - 62.0, gy - 142.0, 124.0, 2.2), Color(0.04, 0.05, 0.09, 0.65))
			draw_rect(Rect2(tx - 68.0, gy - 158.0, 10.0, 6.0), Color(0.14, 0.17, 0.26))
			draw_rect(Rect2(tx + 58.0, gy - 158.0, 10.0, 6.0), Color(0.14, 0.17, 0.26))
			# Sprint 31 (39번): 2층 처마 단청 + 금빛 치미
			_draw_dancheong_eave(tx - 44.0, gy - 143.0, 88.0, tc_dim)
			draw_rect(Rect2(tx - 66.0, gy - 165.0, 6.0, 5.0), Color(0.94 * tc_dim, 0.78 * tc_dim, 0.34 * tc_dim, 0.95))
			draw_rect(Rect2(tx + 60.0, gy - 165.0, 6.0, 5.0), Color(0.94 * tc_dim, 0.78 * tc_dim, 0.34 * tc_dim, 0.95))
			_draw_char_rim(tx, gy - 176.3, 30.0)
		# banner flag
		draw_rect(Rect2(tx + 60.0, gy - 96.0, 3.0, 60.0), Color(0.34, 0.26, 0.16))
		draw_colored_polygon(PackedVector2Array([Vector2(tx + 63.0, gy - 94.0 + sin(anim_time * 4.0) * 1.5), Vector2(tx + 82.0, gy - 90.0 + sin(anim_time * 4.0) * 1.5), Vector2(tx + 63.0, gy - 81.0 + sin(anim_time * 4.0) * 1.5)]), Color(0.66, 0.20, 0.18))
		draw_rect(Rect2(tx + 60.0, gy - 96.0, 3.0, 2.0), Color(0.96, 0.82, 0.38))
	else:
		# campfire base
		_draw_char_shadow(tx, 28.0, gy, 3.0)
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


func _draw_unit_code(u: Dictionary, ui: int) -> void:
	var ux := float(u["x"])
	if ux < _view_l_f or ux > _view_r_f:
		return
	var gy := ground_y
	var job := int(u["job"])
	var t := anim_time + float(ui) * 0.73
	var bob := absf(sin(t * 5.5)) * 2.0
	var step := sin(t * 5.5) * 3.0
	var atk_left := float(u.get("attack_timer", 0.0))
	var working := job in [Job.ARCHER, Job.BUILDER, Job.FARMER, Job.OFFICER] and (atk_left > 0.0 or atk_left <= 0.0 and (phase == Phase.DAY or phase == Phase.NIGHT))
	var atk_swing := sin(t * (11.0 if atk_left > 0.0 else 3.0)) * (8.0 if atk_left > 0.0 else 2.0)
	var skin := _read_char_col(Color(0.95, 0.82, 0.68))
	var skin_d := _read_char_col(Color(0.78, 0.64, 0.52))
	var downed := job == Job.OFFICER and bool(u.get("downed", false))
	# Sprint 34 Fix: 활잡이 대열 깊이 오프셋 — 슬롯별로 발밑을 0~3px 살짝 어긋나게 그려 자연스러운 소폭 중첩 대열로 보이게 한다
	if job == Job.ARCHER and not downed:
		gy += float(u.get("archer_slot_depth", 0.0))
	var y0 := gy - bob
	var sc := 1.0 if downed else READ_CHAR_SCALE
	# 접지 그림자 (가독성 패스: 발밑이 지면에 붙어 보이게)
	_draw_char_shadow(ux, 11.0 * sc, gy, 3.2)
	# 시각 스케일(기준 100% → 120%) — (ux, gy) 기준 확대, 좌표·충돌 박스는 그대로
	_char_tf_begin(ux, gy, sc)
	match job:
		Job.VAGRANT:
			# 방랑자: 흰 누더기 한복(때묻은 자국) + 삿갓 + 보따리 막대 — 멀리서도 흰 한복 실루엣
			draw_rect(Rect2(ux - 7.0, y0 - 24.0, 14.0, 24.0), _read_char_col(Color(0.90, 0.88, 0.82)))
			draw_rect(Rect2(ux - 7.0, y0 - 24.0, 4.0, 24.0), _read_char_col(Color(0.68, 0.66, 0.62)))
			draw_rect(Rect2(ux + 2.0, y0 - 22.0, 4.0, 14.0), _read_char_col(Color(0.99, 0.97, 0.92)))
			draw_rect(Rect2(ux - 2.0, y0 - 18.0, 4.0, 4.0), _read_char_col(Color(0.52, 0.44, 0.34)))
			draw_rect(Rect2(ux - 7.0, y0 - 6.0, 3.0, 3.0), _read_char_col(Color(0.44, 0.42, 0.40)))
			draw_rect(Rect2(ux - 4.0, y0 - 9.0, 8.0, 3.0), _read_char_col(Color(0.34, 0.26, 0.22)))
			draw_rect(Rect2(ux - 6.0 + step, y0 - 4.0, 4.0, 4.0), _read_char_col(Color(0.30, 0.30, 0.34)))
			draw_rect(Rect2(ux + 2.0 - step, y0 - 4.0, 4.0, 4.0), _read_char_col(Color(0.30, 0.30, 0.34)))
			draw_rect(Rect2(ux - 5.0, y0 - 32.0, 10.0, 8.0), skin)
			draw_rect(Rect2(ux - 5.0, y0 - 32.0, 3.0, 8.0), skin_d)
			# 삿갓: 밝은 짚색 챙 + 어두운 테
			draw_rect(Rect2(ux - 10.0, y0 - 36.0, 20.0, 4.0), _read_char_col(Color(0.78, 0.68, 0.44)))
			draw_colored_polygon(PackedVector2Array([Vector2(ux - 10.0, y0 - 36.0), Vector2(ux, y0 - 45.0), Vector2(ux + 10.0, y0 - 36.0)]), _read_char_col(Color(0.90, 0.80, 0.52)))
			draw_line(Vector2(ux - 7.0, y0 - 39.0), Vector2(ux + 7.0, y0 - 39.0), _read_char_col(Color(0.56, 0.46, 0.28)), 1.0)
			draw_line(Vector2(ux + 8.0, y0 - 28.0), Vector2(ux + 15.0, y0 - 44.0), _read_char_col(Color(0.48, 0.34, 0.20)), 2.0)
			draw_circle(Vector2(ux + 16.0, y0 - 46.0), 4.5, _read_char_col(Color(0.78, 0.68, 0.48)))
			draw_rect(Rect2(ux + 14.0, y0 - 46.0, 4.0, 2.0), _read_char_col(Color(0.52, 0.42, 0.30)))
			_draw_char_rim(ux, y0 - 45.2, 5.0)
			_draw_char_shoulder_rim(ux, y0 - 24.0, 8.0, 4.0)
			_draw_scaled_nameplate(ux, gy, gy - 48.0, "방랑자(1)", Color(0.92, 0.92, 0.94))
		Job.PEASANT:
			# 백성: 흰 한복 + 남색 허리띠·고름 + 상투 (멀리서도 흰 블록으로 즉시 읽힘)
			draw_rect(Rect2(ux - 8.0, y0 - 26.0, 16.0, 26.0), _read_char_col(Color(0.98, 0.97, 0.92)))
			draw_rect(Rect2(ux - 8.0, y0 - 26.0, 4.0, 26.0), _read_char_col(Color(0.74, 0.74, 0.70)))
			draw_rect(Rect2(ux + 3.0, y0 - 24.0, 4.0, 21.0), _read_char_col(Color(1.0, 1.0, 0.97)))
			draw_rect(Rect2(ux - 8.0, y0 - 14.0, 16.0, 3.0), _read_char_col(Color(0.20, 0.24, 0.36)))
			draw_line(Vector2(ux + 1.0, y0 - 26.0), Vector2(ux + 3.0, y0 - 18.0), _read_char_col(Color(0.22, 0.28, 0.42)), 1.5)
			draw_rect(Rect2(ux - 6.0 + step, y0 - 4.0, 4.0, 4.0), _read_char_col(Color(0.42, 0.32, 0.24)))
			draw_rect(Rect2(ux + 2.0 - step, y0 - 4.0, 4.0, 4.0), _read_char_col(Color(0.42, 0.32, 0.24)))
			draw_rect(Rect2(ux - 5.0, y0 - 34.0, 10.0, 8.0), skin)
			draw_rect(Rect2(ux - 5.0, y0 - 34.0, 3.0, 8.0), skin_d)
			draw_rect(Rect2(ux - 2.0, y0 - 40.0, 4.0, 6.0), _read_char_col(Color(0.16, 0.14, 0.14)))
			draw_rect(Rect2(ux - 3.0, y0 - 39.0, 6.0, 2.0), _read_char_col(Color(0.82, 0.72, 0.44)))
			_draw_char_rim(ux, y0 - 40.2, 3.2)
			_draw_char_shoulder_rim(ux, y0 - 26.0, 8.0, 4.0)
			_draw_scaled_nameplate(ux, gy, gy - 46.0, "백성", Color(1.0, 0.98, 0.90))
		Job.ARCHER:
			# 활잡이: 초록 전투복 + 갓(넓은 챙·둥근 관) + 큰 활 실루엣
			draw_rect(Rect2(ux - 8.0, y0 - 28.0, 16.0, 28.0), _read_char_col(Color(0.22, 0.64, 0.36)))
			draw_rect(Rect2(ux - 8.0, y0 - 28.0, 5.0, 28.0), _read_char_col(Color(0.14, 0.42, 0.24)))
			draw_rect(Rect2(ux + 2.0, y0 - 26.0, 5.0, 22.0), _read_char_col(Color(0.34, 0.78, 0.44)))
			draw_rect(Rect2(ux - 8.0, y0 - 14.0, 16.0, 3.0), _read_char_col(Color(0.52, 0.34, 0.18)))
			draw_rect(Rect2(ux - 6.0 + step, y0 - 4.0, 4.0, 4.0), _read_char_col(Color(0.32, 0.22, 0.14)))
			draw_rect(Rect2(ux + 2.0 - step, y0 - 4.0, 4.0, 4.0), _read_char_col(Color(0.32, 0.22, 0.14)))
			draw_rect(Rect2(ux - 5.0, y0 - 36.0, 10.0, 8.0), skin)
			draw_rect(Rect2(ux - 5.0, y0 - 36.0, 3.0, 8.0), skin_d)
			# 갓: 넓은 검정 챙 + 둥근 관 + 밝은 갓끈
			draw_rect(Rect2(ux - 13.0, y0 - 41.0, 26.0, 3.5), _read_char_col(Color(0.12, 0.13, 0.16)))
			draw_rect(Rect2(ux - 13.0, y0 - 41.0, 26.0, 1.2), _read_char_col(Color(0.42, 0.46, 0.54)))
			draw_rect(Rect2(ux - 6.0, y0 - 47.5, 12.0, 7.0), _read_char_col(Color(0.16, 0.17, 0.21)))
			draw_rect(Rect2(ux - 6.0, y0 - 47.5, 12.0, 1.5), _read_char_col(Color(0.48, 0.52, 0.60)))
			draw_line(Vector2(ux - 10.0, y0 - 38.0), Vector2(ux - 5.0, y0 - 30.0), _read_char_col(Color(0.90, 0.92, 0.96)), 1.0)
			# 화살통
			draw_rect(Rect2(ux - 12.0, y0 - 31.0, 4.0, 15.0), _read_char_col(Color(0.46, 0.30, 0.16)))
			draw_rect(Rect2(ux - 12.0, y0 - 33.0, 4.0, 3.0), _read_char_col(Color(0.92, 0.86, 0.66)))
			# 큰 활 실루엣: 어두운 밑선 + 밝은 활살 + 현 + 화살촉
			var draw_pull := 3.0 + atk_swing * 0.4
			var bow_x := ux + 9.0 + draw_pull * 0.3
			draw_arc(Vector2(bow_x, y0 - 22.0), 15.0, -1.25, 1.25, 9, READ_OUTLINE_COL, 4.4)
			draw_arc(Vector2(bow_x, y0 - 22.0), 15.0, -1.25, 1.25, 9, _read_char_col(Color(0.90, 0.64, 0.26)), 2.6)
			draw_line(Vector2(bow_x + 4.7, y0 - 36.3), Vector2(bow_x + 4.7, y0 - 7.7), _read_char_col(Color(0.94, 0.92, 0.82)), 1.4)
			var tip_x := bow_x + atk_swing * 0.6
			draw_line(Vector2(ux + 4.0, y0 - 22.0), Vector2(tip_x, y0 - 22.0), _read_char_col(Color(0.96, 0.90, 0.70)), 1.6)
			draw_colored_polygon(PackedVector2Array([Vector2(tip_x + 1.0, y0 - 24.6), Vector2(tip_x + 8.0, y0 - 22.0), Vector2(tip_x + 1.0, y0 - 19.4)]), _read_char_col(Color(0.92, 0.94, 0.98)))
			_draw_char_rim(ux, y0 - 47.8, 6.2)
			_draw_char_shoulder_rim(ux, y0 - 28.0, 8.0, 4.0)
			_draw_scaled_nameplate(ux, gy, gy - 53.0, "활잡이", Color(0.70, 1.0, 0.76))
		Job.BUILDER:
			# 목수: 쪽색 작업복, 머리띠, 망치·톱, 내려찍기 동작
			draw_rect(Rect2(ux - 8.0, y0 - 28.0, 16.0, 28.0), _read_char_col(Color(0.24, 0.48, 0.84)))
			draw_rect(Rect2(ux - 8.0, y0 - 28.0, 5.0, 28.0), _read_char_col(Color(0.16, 0.32, 0.60)))
			draw_rect(Rect2(ux + 2.0, y0 - 26.0, 5.0, 22.0), _read_char_col(Color(0.36, 0.62, 0.94)))
			draw_rect(Rect2(ux - 8.0, y0 - 15.0, 16.0, 3.0), _read_char_col(Color(0.70, 0.54, 0.24)))
			draw_rect(Rect2(ux - 6.0 + step, y0 - 4.0, 4.0, 4.0), _read_char_col(Color(0.28, 0.20, 0.14)))
			draw_rect(Rect2(ux + 2.0 - step, y0 - 4.0, 4.0, 4.0), _read_char_col(Color(0.28, 0.20, 0.14)))
			draw_rect(Rect2(ux - 5.0, y0 - 36.0, 10.0, 8.0), skin)
			draw_rect(Rect2(ux - 5.0, y0 - 36.0, 3.0, 8.0), skin_d)
			draw_rect(Rect2(ux - 6.0, y0 - 40.0, 12.0, 4.0), _read_char_col(Color(0.16, 0.20, 0.30)))
			draw_rect(Rect2(ux - 6.0, y0 - 38.0, 12.0, 2.0), _read_char_col(Color(0.86, 0.26, 0.22)))
			draw_rect(Rect2(ux - 7.0, y0 - 40.0, 3.0, 2.0), _read_char_col(Color(0.86, 0.26, 0.22)))
			var ha := atk_swing * 0.9
			draw_line(Vector2(ux + 8.0, y0 - 20.0), Vector2(ux + 17.0 + ha * 0.4, y0 - 34.0 - ha), _read_char_col(Color(0.58, 0.40, 0.20)), 2.5)
			draw_rect(Rect2(ux + 13.0 + ha * 0.4, y0 - 40.0 - ha, 10.0, 6.0), _read_char_col(Color(0.68, 0.72, 0.76)))
			draw_rect(Rect2(ux + 13.0 + ha * 0.4, y0 - 40.0 - ha, 10.0, 2.0), _read_char_col(Color(0.86, 0.90, 0.94)))
			draw_rect(Rect2(ux - 13.0, y0 - 18.0, 5.0, 10.0), _read_char_col(Color(0.56, 0.60, 0.64)))
			_draw_char_rim(ux, y0 - 40.2, 6.0)
			_draw_char_shoulder_rim(ux, y0 - 28.0, 8.0, 4.0)
			_draw_scaled_nameplate(ux, gy, gy - 48.0, "목수", Color(0.70, 0.86, 1.0))
		Job.FARMER:
			# 농민: 노란 베옷, 넓은 삿갓, 낫·괭이질 동작
			draw_rect(Rect2(ux - 8.0, y0 - 28.0, 16.0, 28.0), _read_char_col(Color(0.86, 0.70, 0.20)))
			draw_rect(Rect2(ux - 8.0, y0 - 28.0, 5.0, 28.0), _read_char_col(Color(0.68, 0.52, 0.14)))
			draw_rect(Rect2(ux + 2.0, y0 - 26.0, 5.0, 22.0), _read_char_col(Color(0.96, 0.82, 0.34)))
			draw_rect(Rect2(ux - 8.0, y0 - 14.0, 16.0, 3.0), _read_char_col(Color(0.46, 0.36, 0.20)))
			draw_rect(Rect2(ux - 6.0 + step, y0 - 4.0, 4.0, 4.0), _read_char_col(Color(0.36, 0.26, 0.16)))
			draw_rect(Rect2(ux + 2.0 - step, y0 - 4.0, 4.0, 4.0), _read_char_col(Color(0.36, 0.26, 0.16)))
			draw_rect(Rect2(ux - 5.0, y0 - 34.0, 10.0, 8.0), skin)
			draw_rect(Rect2(ux - 5.0, y0 - 34.0, 3.0, 8.0), skin_d)
			draw_colored_polygon(PackedVector2Array([Vector2(ux - 14.0, y0 - 36.0), Vector2(ux - 8.0, y0 - 43.0), Vector2(ux + 8.0, y0 - 43.0), Vector2(ux + 14.0, y0 - 36.0), Vector2(ux + 8.0, y0 - 36.0), Vector2(ux - 8.0, y0 - 36.0)]), _read_char_col(Color(0.90, 0.80, 0.42)))
			draw_rect(Rect2(ux - 14.0, y0 - 37.0, 28.0, 2.0), _read_char_col(Color(0.70, 0.58, 0.28)))
			var fa := atk_swing * 0.8
			draw_line(Vector2(ux + 8.0, y0 - 16.0), Vector2(ux + 18.0, y0 - 26.0 - fa), _read_char_col(Color(0.54, 0.38, 0.20)), 2.5)
			draw_arc(Vector2(ux + 20.0, y0 - 28.0 - fa), 7.0, PI * 0.9, PI * 1.7, 8, _read_char_col(Color(0.82, 0.84, 0.86)), 2.5)
			_draw_char_rim(ux, y0 - 43.2, 6.5)
			_draw_char_shoulder_rim(ux, y0 - 28.0, 8.0, 4.0)
			_draw_scaled_nameplate(ux, gy, gy - 48.0, "농민", Color(1.0, 0.92, 0.56))
		Job.OFFICER:
			if downed:
				# Sprint 28 (24번): 쓰러진 무관 — 그 자리에 넘어져 누운 픽셀 자세 + 엽전을 줘야 한다는 표시
				var dcost := get_officer_revive_cost()
				var dpaid := clampi(int(u.get("revive_coins", 0)), 0, dcost)
				var dneed := maxi(0, dcost - dpaid)
				var dpulse := 0.5 + 0.5 * sin(t * 4.0)
				draw_rect(Rect2(ux - 26.0, gy - 3.0, 54.0, 3.0), Color(0.06, 0.05, 0.05, 0.30))
				# 누운 몸통(진홍 군복) — 머리 쪽으로 쓰러져 있다
				draw_rect(Rect2(ux - 18.0, gy - 14.0, 32.0, 11.0), Color(0.60, 0.17, 0.19))
				draw_rect(Rect2(ux - 18.0, gy - 14.0, 9.0, 11.0), Color(0.44, 0.12, 0.14))
				draw_rect(Rect2(ux - 4.0, gy - 13.0, 8.0, 8.0), Color(0.86, 0.70, 0.30))
				draw_rect(Rect2(ux - 2.0, gy - 11.0, 4.0, 4.0), Color(0.30, 0.42, 0.64))
				# 다리
				draw_rect(Rect2(ux + 14.0, gy - 12.0, 10.0, 4.0), Color(0.20, 0.14, 0.12))
				draw_rect(Rect2(ux + 14.0, gy - 7.0, 10.0, 4.0), Color(0.20, 0.14, 0.12))
				# 굴러떨어진 전립과 붉은 털
				draw_rect(Rect2(ux - 31.0, gy - 13.0, 12.0, 9.0), Color(0.20, 0.20, 0.24))
				draw_rect(Rect2(ux - 31.0, gy - 13.0, 12.0, 3.0), Color(0.30, 0.30, 0.36))
				draw_rect(Rect2(ux - 23.0, gy - 18.0, 4.0, 5.0), Color(0.86, 0.26, 0.22))
				# 옆에 내려놓인 창
				draw_line(Vector2(ux - 34.0, gy - 4.0), Vector2(ux + 34.0, gy - 7.0), Color(0.60, 0.46, 0.28), 2.5)
				draw_line(Vector2(ux - 34.0, gy - 4.0), Vector2(ux + 34.0, gy - 7.0), Color(0.76, 0.62, 0.40), 1.0)
				draw_colored_polygon(PackedVector2Array([Vector2(ux + 34.0, gy - 10.5), Vector2(ux + 44.0, gy - 7.5), Vector2(ux + 34.0, gy - 4.5)]), Color(0.92, 0.94, 0.98))
				# 동전(엽전)을 줘야 한다는 표시: 엽전 아이콘 + 비용 문구 패널 (세자 머리 위로 겹치지 않게 높게)
				var dlabel := get_officer_revive_prompt_text(u)
				var dtw := KOREAN_FONT.get_string_size(dlabel, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
				var dpw := dtw + 34.0
				var dcol := Color(1.0, 0.88, 0.40) if (dneed > 0 and king_coins >= dneed) else Color(1.0, 0.92, 0.86)
				draw_rect(Rect2(ux - dpw * 0.5, gy - 128.0, dpw, 21.0), Color(0.08, 0.06, 0.05, 0.86))
				draw_rect(Rect2(ux - dpw * 0.5, gy - 128.0, dpw, 1.5), Color(0.90, 0.72, 0.28, 0.9))
				_draw_yeopjeon(Vector2(ux - dpw * 0.5 + 13.0, gy - 117.5), 6.5)
				draw_string(KOREAN_FONT, Vector2(ux - dpw * 0.5 + 24.0, gy - 113.0), dlabel, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, dcol)
				var darrow_y := gy - 105.0 - dpulse * 4.0
				draw_colored_polygon(PackedVector2Array([Vector2(ux - 7.0, darrow_y), Vector2(ux + 7.0, darrow_y), Vector2(ux, darrow_y + 8.0)]), Color(1.0, 0.86, 0.36, 0.6 + 0.4 * dpulse))
				if dcost > 1:
					_draw_cost_pips(ux, gy - 148.0, dpaid, dcost)
				_char_tf_end()
				return
			# Sprint 26 (21번): 창 근접 공격 — 진홍 군복·전립, 양손으로 수평으로 든 긴 창, 찌르기(lunge) 동작
			# Sprint 33 가독성: 갑옷 명암(어깨 견갑·찰갑 선·금빛 흉배)과 큰 창날로 실루엣 강화
			var face := 1.0 if float(u.get("facing", 1.0)) >= 0.0 else -1.0
			var thrust_sec := float(balance.get_value("officer", "thrust_anim_sec", 0.26))
			var th_left := float(u.get("thrust_timer", 0.0))
			var th_env := 0.0
			if th_left > 0.0 and thrust_sec > 0.0:
				th_env = sin(clampf(1.0 - th_left / thrust_sec, 0.0, 1.0) * PI)
			var bx := ux + face * th_env * 9.0
			var off_red := _read_char_col(Color(0.68, 0.16, 0.18))
			var off_red_d := _read_char_col(Color(0.40, 0.09, 0.11))
			var off_red_hi := _read_char_col(Color(0.90, 0.32, 0.26))
			var armor_dark := _read_char_col(Color(0.20, 0.15, 0.16))
			var armor_hi := _read_char_col(Color(0.56, 0.44, 0.30))
			# 몸통 (3단 명암)
			draw_rect(Rect2(bx - 10.0, y0 - 34.0, 20.0, 34.0), off_red)
			draw_rect(Rect2(bx - 10.0, y0 - 34.0, 6.0, 34.0), off_red_d)
			draw_rect(Rect2(bx + 3.0, y0 - 32.0, 5.0, 28.0), off_red_hi)
			# 찰갑(갑옷 비늘) 가로선 — 명암 분리
			for li in range(3):
				draw_rect(Rect2(bx - 9.0, y0 - 29.0 + float(li) * 7.0, 18.0, 1.4), Color(armor_dark.r, armor_dark.g, armor_dark.b, 0.72))
			# 어깨 견갑 (양쪽) — 어두운 테 + 밝은 판 + 금빛 못
			draw_rect(Rect2(bx - 13.0, y0 - 36.0, 6.0, 7.0), armor_dark)
			draw_rect(Rect2(bx - 13.0, y0 - 36.0, 6.0, 2.4), armor_hi)
			draw_rect(Rect2(bx + 7.0, y0 - 36.0, 6.0, 7.0), armor_dark)
			draw_rect(Rect2(bx + 7.0, y0 - 36.0, 6.0, 2.4), armor_hi)
			# 갑옷 흉배·금빛 허리띠
			draw_rect(Rect2(bx - 4.0, y0 - 26.0, 8.0, 8.0), _read_char_col(Color(0.94, 0.78, 0.32)))
			draw_rect(Rect2(bx - 2.0, y0 - 24.0, 4.0, 4.0), _read_char_col(Color(0.30, 0.42, 0.64)))
			draw_rect(Rect2(bx - 10.0, y0 - 34.0, 20.0, 3.0), _read_char_col(Color(0.96, 0.82, 0.38)))
			draw_rect(Rect2(bx - 8.0 + step, y0 - 4.0, 4.0, 4.0), _read_char_col(Color(0.20, 0.14, 0.12)))
			draw_rect(Rect2(bx + 4.0 - step, y0 - 4.0, 4.0, 4.0), _read_char_col(Color(0.20, 0.14, 0.12)))
			# 전립: 어두운 철모 + 밝은 능선 + 붉은 털
			draw_rect(Rect2(bx - 7.0, y0 - 46.0, 14.0, 10.0), _read_char_col(Color(0.16, 0.17, 0.22)))
			draw_rect(Rect2(bx - 7.0, y0 - 46.0, 14.0, 2.6), _read_char_col(Color(0.46, 0.50, 0.58)))
			draw_rect(Rect2(bx - 2.0, y0 - 52.0, 4.0, 6.0), _read_char_col(Color(0.92, 0.24, 0.20)))
			# 창: 어두운 밑선 + 목재 + 밝은 촉 (찌를 때 face 방향으로 쭉 뻗는다)
			var butt_x := bx - face * (14.0 - th_env * 6.0)
			var tip_x := bx + face * (44.0 + th_env * 34.0)
			var sy := y0 - 28.0
			draw_line(Vector2(butt_x, sy + 4.0), Vector2(tip_x, sy), READ_OUTLINE_COL, 5.2)
			draw_line(Vector2(butt_x, sy + 4.0), Vector2(tip_x, sy), _read_char_col(Color(0.62, 0.46, 0.26)), 3.0)
			draw_line(Vector2(butt_x, sy + 4.0), Vector2(tip_x, sy), _read_char_col(Color(0.80, 0.64, 0.40)), 1.2)
			draw_colored_polygon(PackedVector2Array([Vector2(tip_x, sy - 6.0), Vector2(tip_x + face * 15.0, sy), Vector2(tip_x, sy + 6.0)]), _read_char_col(Color(0.94, 0.96, 1.0)))
			draw_colored_polygon(PackedVector2Array([Vector2(tip_x - face * 2.0, sy - 3.0), Vector2(tip_x + face * 9.0, sy), Vector2(tip_x - face * 2.0, sy + 3.0)]), _read_char_col(Color(1.0, 1.0, 1.0)))
			# 붉은 창술 (창날 아래 술)
			var fl := sin(t * 5.0) * 2.0
			draw_colored_polygon(PackedVector2Array([Vector2(tip_x - face * 4.0, sy + 3.0), Vector2(tip_x - face * 14.0, sy + 10.0 + fl), Vector2(tip_x - face * 2.0, sy + 8.0)]), _read_char_col(Color(0.90, 0.24, 0.20)))
			if th_env > 0.35:
				draw_line(Vector2(tip_x - face * 20.0, sy), Vector2(tip_x + face * 6.0, sy), Color(1.0, 0.96, 0.82, 0.75 * th_env), 2.0)
			_draw_char_rim(bx, y0 - 52.2, 3.6)
			_draw_char_shoulder_rim(bx, y0 - 36.0, 13.0, 5.0)
			# 이름표: 무관 HP (쓰러지면 '쓰러짐')
			var hp_txt := "무관"
			if float(u.get("max_hp", 0.0)) > 0.0:
				if downed:
					hp_txt = "무관(쓰러짐)"
				else:
					hp_txt = "무관 %d/%d" % [int(ceil(float(u.get("hp", 0.0)))), int(float(u.get("max_hp", 0.0)))]
			_draw_scaled_nameplate(ux, gy, gy - 62.0, hp_txt, Color(1.0, 0.72, 0.72))
	# Sprint 18: 들고 있는 수입 엽전 (세자 앞에서 뱉는다)
	var carry18 := int(u.get("carry_coins", 0))
	if carry18 > 0:
		for ci in range(mini(carry18, 6)):
			_draw_yeopjeon(Vector2(ux + 13.0 + float(ci % 2) * 8.0, gy - 56.0 - float(ci / 2) * 7.0), 4.5)
		_draw_scaled_nameplate(ux, gy, gy - 80.0, "엽전 %d" % carry18, Color(1.0, 0.90, 0.52))
	_char_tf_end()


func _draw_dokkaebi_code(e: Dictionary) -> void:
	var ex := float(e["x"])
	if ex < _view_l_f or ex > _view_r_f:
		return
	var gy := ground_y
	var variant := str(e.get("variant", "normal"))
	var t := anim_time + ex * 0.013
	var bribed := bool(e.get("bribed", false))
	var stagger := float(e.get("stagger_timer", 0.0))
	var windup := float(e.get("thief_windup", 0.0))
	if bool(e.get("carrying_seal", false)):
		# Sprint 22: 어보를 들고 도망가는 도깨비 — 금빛 오라 · 남은 시간 바 · 머리 위 카운트다운
		var cfx := float(e["x"])
		var gate_x := float(e.get("seal_escape_gate_x", cfx))
		var spd_c := maxf(1.0, float(e.get("seal_escape_speed", 1.0)))
		var tot_c := maxf(1.0, float(e.get("seal_escape_total_dist", absf(gate_x - cfx))))
		var prog_c := clampf(1.0 - absf(gate_x - cfx) / tot_c, 0.0, 1.0)
		draw_circle(Vector2(cfx, gy - 34.0), 38.0, Color(1.0, 0.78, 0.24, 0.14 + 0.06 * sin(t * 9.0)))
		draw_arc(Vector2(cfx, gy - 34.0), 30.0, 0.0, TAU, 20, Color(1.0, 0.86, 0.36, 0.55), 2.0)
		draw_rect(Rect2(cfx - 30.0, gy - 132.0, 60.0, 7.0), Color(0.08, 0.07, 0.06, 0.82))
		draw_rect(Rect2(cfx - 30.0, gy - 132.0, 60.0 * prog_c, 7.0), Color(1.0, 0.42, 0.30))
		_draw_nameplate(cfx, gy - 138.0, "어보! 귀문까지 %.1fs" % (absf(gate_x - cfx) / spd_c), Color(1.0, 0.86, 0.36))
	if variant == "flyer":
		# 날도깨비: 겹눈·박쥐 날개, 공중 부양
		var hover := gy - 52.0 + sin(t * 5.5) * 7.0
		var wing_flap := sin(t * 16.0) * 10.0
		var tint := _read_char_col(Color(0.90, 0.18, 0.52))
		_draw_char_shadow(ex, 12.0 * READ_DOKKAEBI_SCALE, gy, 3.0)
		_char_tf_begin(ex, gy, READ_DOKKAEBI_SCALE)
		# 날개 (2겹, 반투명)
		draw_colored_polygon(PackedVector2Array([Vector2(ex - 8.0, hover - 4.0), Vector2(ex - 34.0, hover - 20.0 - wing_flap), Vector2(ex - 26.0, hover + 2.0), Vector2(ex - 10.0, hover + 6.0)]), Color(0.56, 0.14, 0.44, 0.88))
		draw_colored_polygon(PackedVector2Array([Vector2(ex + 8.0, hover - 4.0), Vector2(ex + 34.0, hover - 20.0 - wing_flap), Vector2(ex + 26.0, hover + 2.0), Vector2(ex + 10.0, hover + 6.0)]), Color(0.56, 0.14, 0.44, 0.88))
		draw_colored_polygon(PackedVector2Array([Vector2(ex - 8.0, hover - 2.0), Vector2(ex - 22.0, hover + 6.0), Vector2(ex - 8.0, hover + 8.0)]), Color(0.72, 0.18, 0.50, 0.65))
		draw_colored_polygon(PackedVector2Array([Vector2(ex + 8.0, hover - 2.0), Vector2(ex + 22.0, hover + 6.0), Vector2(ex + 8.0, hover + 8.0)]), Color(0.72, 0.18, 0.50, 0.65))
		# 몸통
		draw_rect(Rect2(ex - 11.0, hover - 2.0, 22.0, 22.0), tint)
		draw_rect(Rect2(ex - 11.0, hover - 2.0, 6.0, 22.0), tint.darkened(0.26))
		draw_rect(Rect2(ex + 3.0, hover, 6.0, 16.0), tint.lightened(0.16))
		draw_colored_polygon(PackedVector2Array([Vector2(ex - 8.0, hover - 2.0), Vector2(ex - 4.0, hover - 12.0), Vector2(ex, hover - 2.0)]), Color(0.98, 0.94, 0.84))
		draw_colored_polygon(PackedVector2Array([Vector2(ex + 8.0, hover - 2.0), Vector2(ex + 4.0, hover - 12.0), Vector2(ex, hover - 2.0)]), Color(0.98, 0.94, 0.84))
		draw_circle(Vector2(ex - 5.0, hover + 6.0), 6.0, Color(0.72, 0.40, 1.0, 0.45))
		draw_circle(Vector2(ex + 5.0, hover + 6.0), 6.0, Color(0.72, 0.40, 1.0, 0.45))
		draw_rect(Rect2(ex - 7.0, hover + 4.0, 4.0, 4.0), _read_char_col(Color(0.90, 0.60, 1.0)))
		draw_rect(Rect2(ex + 3.0, hover + 4.0, 4.0, 4.0), _read_char_col(Color(0.90, 0.60, 1.0)))
		draw_rect(Rect2(ex - 6.2, hover + 4.8, 2.0, 2.0), Color(1.0, 0.95, 1.0))
		draw_rect(Rect2(ex + 3.8, hover + 4.8, 2.0, 2.0), Color(1.0, 0.95, 1.0))
		# 작은 발톱
		draw_rect(Rect2(ex - 7.0, hover + 20.0, 3.0, 4.0), Color(0.96, 0.90, 0.78))
		draw_rect(Rect2(ex + 4.0, hover + 20.0, 3.0, 4.0), Color(0.96, 0.90, 0.78))
		draw_circle(Vector2(ex, hover + 8.0), 18.0, Color(0.94, 0.22, 0.56, 0.10))
		var lbl_f := "날도깨비"
		if bribed:
			draw_circle(Vector2(ex, hover - 22.0), 6.0, Color(1.0, 0.86, 0.30))
			draw_rect(Rect2(ex - 2.0, hover - 24.0, 4.0, 4.0), Color(0.4, 0.3, 0.1))
		_draw_char_rim(ex, hover - 13.2, 4.6)
		_draw_scaled_nameplate(ex, gy, hover - 28.0, lbl_f, Color(1.0, 0.56, 0.84))
		_char_tf_end()
		return
	var tint := _read_char_col(Color(0.82, 0.20, 0.24))
	var w := 24.0
	var h := 40.0
	var label := str(e.get("label", "도깨비"))
	var speed_anim := 6.0
	if variant == "swift":
		tint = _read_char_col(Color(0.50, 0.32, 0.68))
		w = 16.0
		h = 28.0
		label = "잡귀"
		speed_anim = 10.0
	elif variant == "brute":
		tint = _read_char_col(Color(0.56, 0.10, 0.16))
		w = 42.0
		h = 62.0
		label = "거대 도깨비"
		speed_anim = 4.5
	elif variant == "weak":
		# Sprint 32 (41번): 첫 귀문 조우의 약한 도깨비 — 작고 연한 몸집(실루엣은 같은 뿔·방망이)
		tint = _read_char_col(Color(0.66, 0.34, 0.34))
		w = 18.0
		h = 30.0
		speed_anim = 8.0
	elif variant == "thief":
		# 어보도둑: 검은 도복 + 금빛 복면 + 붉은 띠 + 어보 자루
		var ty := gy - 46.0 + sin(t * 7.0) * 2.0
		_draw_char_shadow(ex, 13.0 * READ_DOKKAEBI_SCALE, gy, 3.0)
		_char_tf_begin(ex, gy, READ_DOKKAEBI_SCALE)
		draw_rect(Rect2(ex - 9.0, ty, 18.0, 34.0), Color(0.14, 0.12, 0.18))
		draw_rect(Rect2(ex - 9.0, ty, 5.0, 34.0), Color(0.08, 0.07, 0.12))
		draw_rect(Rect2(ex - 9.0, ty + 18.0, 18.0, 4.0), Color(0.82, 0.20, 0.20))
		draw_rect(Rect2(ex - 6.0, ty + 32.0 + sin(t * 14.0) * 2.5, 5.0, 12.0), Color(0.10, 0.09, 0.14))
		draw_rect(Rect2(ex + 1.0, ty + 32.0 - sin(t * 14.0) * 2.5, 5.0, 12.0), Color(0.10, 0.09, 0.14))
		# 금빛 복면 얼굴
		draw_rect(Rect2(ex - 7.0, ty - 10.0, 14.0, 11.0), Color(0.80, 0.64, 0.22))
		draw_rect(Rect2(ex - 7.0, ty - 10.0, 14.0, 3.0), Color(0.96, 0.84, 0.36))
		draw_rect(Rect2(ex - 5.0, ty - 5.0, 4.0, 3.0), _read_char_col(Color(0.90, 0.60, 1.0)))
		draw_rect(Rect2(ex + 1.0, ty - 5.0, 4.0, 3.0), _read_char_col(Color(0.90, 0.60, 1.0)))
		# 머리 수건 + 금관 장식
		draw_rect(Rect2(ex - 8.0, ty - 15.0, 16.0, 5.0), Color(0.24, 0.16, 0.20))
		draw_rect(Rect2(ex - 2.0, ty - 19.0, 4.0, 5.0), Color(0.96, 0.84, 0.32))
		# 어보 자루 (등 뒤)
		draw_circle(Vector2(ex + 10.0, ty + 10.0), 7.0, Color(0.56, 0.40, 0.22))
		draw_rect(Rect2(ex + 7.0, ty + 6.0, 6.0, 7.0), Color(1.0, 0.90, 0.32))
		draw_circle(Vector2(ex, ty + 14.0), 22.0, Color(1.0, 0.72, 0.20, 0.08 + 0.04 * sin(t * 8.0)))
		if windup > 0.0:
			# 0.9초 금빛 경고: 느낌표 + 남은 시간 링
			var frac := clampf(windup / maxf(0.05, float(e.get("steal_windup_sec", 0.9))), 0.0, 1.0)
			draw_arc(Vector2(ex, ty - 4.0), 26.0, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - frac), 20, Color(1.0, 0.86, 0.30, 0.95), 3.5)
			draw_rect(Rect2(ex - 3.0, ty - 54.0, 6.0, 16.0), Color(1.0, 0.80, 0.20))
			draw_rect(Rect2(ex - 3.0, ty - 35.0, 6.0, 5.0), Color(1.0, 0.80, 0.20))
			draw_circle(Vector2(ex, ty - 4.0), 14.0, Color(1.0, 0.86, 0.30, 0.18 + 0.12 * sin(t * 18.0)))
		_draw_scaled_nameplate(ex, gy, ty - 26.0, "어보도둑", Color(1.0, 0.86, 0.36))
		_char_tf_end()
		return
	elif bool(e.get("from_peddler", false)):
		label = "도깨비(꽝)"
	# Sprint 18: 돌진 공격 — 예비 동작(붉은 링 + 느낌표 텔레그래프) / 돌진(잔상)
	var dash_state := str(e.get("dash_state", ""))
	if dash_state == "windup":
		var wp := 1.0 - clampf(float(e.get("dash_timer", 0.0)) / 0.5, 0.0, 1.0)
		draw_circle(Vector2(ex, gy - h * 0.5), w * 1.5 + wp * 12.0, Color(1.0, 0.30, 0.16, 0.14 + 0.10 * wp))
		draw_arc(Vector2(ex, gy - h * 0.5), w * 1.15 + wp * 14.0, -PI * 0.5, -PI * 0.5 + TAU * wp, 20, Color(1.0, 0.42, 0.20, 0.95), 3.0)
		draw_rect(Rect2(ex - 3.0, gy - h - 40.0, 6.0, 16.0), Color(1.0, 0.36, 0.22))
		draw_rect(Rect2(ex - 3.0, gy - h - 20.0, 6.0, 5.0), Color(1.0, 0.36, 0.22))
	elif dash_state == "dash":
		for di in range(1, 4):
			var aix := ex - float(e.get("dash_dir", 1.0)) * float(di) * 15.0
			draw_rect(Rect2(aix - w * 0.4, gy - h * 0.9, w * 0.8, h * 0.8), Color(tint.r, tint.g, tint.b, 0.30 - float(di) * 0.08))
	if bribed:
		tint = tint.lerp(Color(0.92, 0.72, 0.30), 0.45)
	var stride := sin(t * speed_anim) * (3.0 if variant != "brute" else 1.5)
	var horn_w := maxf(4.0, w * 0.22)
	# 위험 발광 (어둠 속에서 붉은 기운)
	if phase == Phase.NIGHT:
		draw_circle(Vector2(ex, gy - h * 0.5), w * 1.25, Color(0.92, 0.20, 0.24, 0.07 + 0.02 * sin(t * 5.0)))
	# Sprint 33 가독성: 접지 그림자 + 외곽선 + 표시 배율(118%)
	_draw_char_shadow(ex, w * 0.56 * READ_DOKKAEBI_SCALE, gy, 3.2)
	_char_tf_begin(ex, gy, READ_DOKKAEBI_SCALE)
	# 몸통 (3단 명암)
	draw_rect(Rect2(ex - w * 0.5, gy - h, w, h), tint)
	draw_rect(Rect2(ex - w * 0.5, gy - h, w * 0.26, h), tint.darkened(0.26))
	draw_rect(Rect2(ex + w * 0.22, gy - h + 4.0, w * 0.24, h - 10.0), tint.lightened(0.14))
	# 배 / 허리띠
	draw_rect(Rect2(ex - w * 0.24, gy - h * 0.44, w * 0.48, h * 0.20), tint.lightened(0.24))
	draw_rect(Rect2(ex - w * 0.5, gy - h * 0.50, w, 3.0 if variant != "brute" else 5.0), Color(0.30, 0.20, 0.14))
	# 발
	draw_rect(Rect2(ex - w * 0.46 + stride, gy - 6.0, w * 0.30, 6.0), tint.darkened(0.36))
	draw_rect(Rect2(ex + w * 0.16 - stride, gy - 6.0, w * 0.30, 6.0), tint.darkened(0.36))
	# 뿔 (밝은 뿔 + 그림자)
	draw_colored_polygon(PackedVector2Array([Vector2(ex - w * 0.42, gy - h), Vector2(ex - w * 0.48, gy - h - horn_w * 2.2), Vector2(ex - w * 0.30, gy - h)]), Color(0.98, 0.94, 0.82))
	draw_colored_polygon(PackedVector2Array([Vector2(ex + w * 0.30, gy - h), Vector2(ex + w * 0.48, gy - h - horn_w * 2.2), Vector2(ex + w * 0.42, gy - h)]), Color(0.98, 0.94, 0.82))
	# Sprint 33 가독성: 이마 위 림라이트 (낮 따뜻한 빛 / 밤 달빛 청백)
	_draw_char_rim(ex, gy - h - 0.4, maxf(5.0, w * 0.24))
	# 눈 (이글거리는 노랑 + 어두운 눈두덩)
	var eye_y := gy - h + maxf(6.0, h * 0.18)
	draw_rect(Rect2(ex - w * 0.32, eye_y - 2.0, w * 0.26, 9.0), tint.darkened(0.32))
	draw_rect(Rect2(ex + w * 0.06, eye_y - 2.0, w * 0.26, 9.0), tint.darkened(0.32))
	# Sprint 33 가독성: 도깨비 보랏빛 눈 (축소 화면에서도 즉시 구분) — 발광 링 + 보랏빛 눈동자 + 흰 하이라이트
	var deye := _read_char_col(Color(0.90, 0.60, 1.0))
	draw_circle(Vector2(ex - w * 0.26 + 2.5, eye_y + 3.0), maxf(5.5, w * 0.24), Color(0.72, 0.40, 1.0, 0.42))
	draw_circle(Vector2(ex + w * 0.10 + 2.5, eye_y + 3.0), maxf(5.5, w * 0.24), Color(0.72, 0.40, 1.0, 0.42))
	draw_rect(Rect2(ex - w * 0.26, eye_y + 1.0, 5.0, 4.0), deye)
	draw_rect(Rect2(ex + w * 0.10, eye_y + 1.0, 5.0, 4.0), deye)
	draw_rect(Rect2(ex - w * 0.26 + 1.5, eye_y + 1.8, 2.0, 2.0), Color(1.0, 0.95, 1.0))
	draw_rect(Rect2(ex + w * 0.10 + 1.5, eye_y + 1.8, 2.0, 2.0), Color(1.0, 0.95, 1.0))
	# 입 / 송곳니
	if variant == "swift":
		draw_rect(Rect2(ex - 4.0, eye_y + 10.0, 8.0, 3.0), Color(0.96, 0.90, 0.80))
	else:
		draw_rect(Rect2(ex - w * 0.20, gy - h * 0.66, w * 0.40, 3.0), Color(0.16, 0.05, 0.06))
		draw_rect(Rect2(ex - w * 0.16, gy - h * 0.66, 3.0, 5.0), Color(0.98, 0.94, 0.84))
		draw_rect(Rect2(ex + w * 0.10, gy - h * 0.66, 3.0, 5.0), Color(0.98, 0.94, 0.84))
	# 무기: 몽둥이 (기본) / 쌍단도 (잡귀) / 바위·멧돌 (거대)
	var club_w := maxf(6.0, w * 0.30)
	if variant == "swift":
		draw_rect(Rect2(ex - w * 0.5 - 8.0, gy - h * 0.72, 8.0, 3.0), Color(0.86, 0.84, 0.76))
		draw_rect(Rect2(ex + w * 0.5, gy - h * 0.72, 8.0, 3.0), Color(0.86, 0.84, 0.76))
		# 붉은 두건 자락
		draw_colored_polygon(PackedVector2Array([Vector2(ex - 6.0, gy - h), Vector2(ex - 20.0 - sin(t * 9.0) * 4.0, gy - h + 2.0), Vector2(ex - 6.0, gy - h + 7.0)]), Color(0.86, 0.22, 0.24))
	elif variant == "brute":
		# 어깨 바위 + 큰 몽둥이 + 바위 투척 예고
		draw_circle(Vector2(ex - w * 0.42, gy - h * 0.82), 9.0, Color(0.40, 0.34, 0.32))
		draw_circle(Vector2(ex + w * 0.40, gy - h * 0.80), 9.0, Color(0.40, 0.34, 0.32))
		draw_circle(Vector2(ex - w * 0.46, gy - h * 0.86), 3.0, Color(0.56, 0.48, 0.44))
		var rock_t := float(e.get("rock_timer", 5.0))
		draw_rect(Rect2(ex + w * 0.5, gy - h * 0.78, club_w + 4.0, h * 0.62), Color(0.34, 0.24, 0.18))
		draw_rect(Rect2(ex + w * 0.5, gy - h * 0.78, club_w + 4.0, 6.0), Color(0.48, 0.36, 0.26))
		if rock_t < 1.0:
			draw_circle(Vector2(ex + w * 0.72, gy - h - 8.0), 11.0, Color(0.42, 0.40, 0.40))
			draw_circle(Vector2(ex + w * 0.72 - 3.0, gy - h - 11.0), 4.0, Color(0.62, 0.60, 0.58))
		var ratio := clampf(float(e["hp"]) / maxf(1.0, float(e["max_hp"])), 0.0, 1.0)
		draw_rect(Rect2(ex - w * 0.5, gy - h - horn_w * 2.0 - 8.0, w, 4.0), Color(0.20, 0.06, 0.08))
		draw_rect(Rect2(ex - w * 0.5, gy - h - horn_w * 2.0 - 8.0, w * ratio, 4.0), Color(0.96, 0.34, 0.30))
	else:
		draw_rect(Rect2(ex + w * 0.5, gy - h * 0.80, club_w, h * 0.55), Color(0.34, 0.24, 0.18))
		draw_rect(Rect2(ex + w * 0.5, gy - h * 0.80, club_w, 5.0), Color(0.50, 0.38, 0.28))
		draw_rect(Rect2(ex + w * 0.5 + club_w * 0.3, gy - h * 0.80 - 5.0, 4.0, 5.0), Color(0.72, 0.74, 0.76))
	# 상태 표시: 경직(별 회전), 뇌물(엽전 + 멍), 날도깨비 아님
	if stagger > 0.0:
		for k in range(3):
			var ang := t * 6.0 + float(k) * TAU / 3.0
			draw_circle(Vector2(ex + cos(ang) * 14.0, gy - h - 14.0 + sin(ang) * 4.0), 2.5, Color(1.0, 0.90, 0.40))
	if bribed:
		draw_circle(Vector2(ex, gy - h - horn_w * 2.0 - 18.0), 7.0, Color(1.0, 0.86, 0.30))
		draw_rect(Rect2(ex - 2.0, gy - h - horn_w * 2.0 - 20.0, 4.0, 4.0), Color(0.42, 0.30, 0.10))
		_draw_scaled_nameplate(ex, gy, gy - h - horn_w * 2.0 - 30.0, "뇌물", Color(1.0, 0.90, 0.52))
		_char_tf_end()
		return
	if variant == "brute" or float(e.get("hp", 1.0)) < float(e.get("max_hp", 1.0)) - 0.01:
		var hr := clampf(float(e["hp"]) / maxf(1.0, float(e["max_hp"])), 0.0, 1.0)
		if variant != "brute":
			draw_rect(Rect2(ex - w * 0.5, gy - h - horn_w * 2.0 - 6.0, w, 3.0), Color(0.14, 0.05, 0.06))
			draw_rect(Rect2(ex - w * 0.5, gy - h - horn_w * 2.0 - 6.0, w * hr, 3.0), Color(0.94, 0.34, 0.30))
	_draw_scaled_nameplate(ex, gy, gy - h - horn_w * 2.0 - 10.0, label, Color(0.86, 0.72, 1.0) if variant == "swift" else Color(1.0, 0.58, 0.58))
	_char_tf_end()


func _draw_mount_sprite(mount_id: String, kx: float, gy: float, facing: float, moving: bool, cycle: float) -> void:
	var gallop := sin(cycle)
	var bob := (absf(gallop) * 2.2) if moving else sin(anim_time * 2.2) * 0.8
	var saddle_y := gy - 30.0
	var hy := gy - bob * 0.35
	if mount_id == "cheongryong":
		# 청룡: 비늘·뿔·수염·등지느러미·긴 꼬리
		var body_col := Color(0.14, 0.44, 0.62)
		var dark := Color(0.08, 0.28, 0.44)
		var light := Color(0.34, 0.72, 0.86)
		var scale_col := Color(0.20, 0.56, 0.72)
		# 꼬리 (구불)
		var tail_w := sin(anim_time * 4.0 + cycle) * 6.0
		draw_colored_polygon(PackedVector2Array([
			Vector2(kx - facing * 22.0, hy - 26.0),
			Vector2(kx - facing * 54.0, hy - 38.0 - gallop * 4.0 + tail_w * 0.4),
			Vector2(kx - facing * 64.0, hy - 22.0 + tail_w * 0.6),
			Vector2(kx - facing * 26.0, hy - 14.0),
		]), dark)
		draw_colored_polygon(PackedVector2Array([
			Vector2(kx - facing * 58.0, hy - 30.0 + tail_w * 0.5), Vector2(kx - facing * 72.0, hy - 38.0 + tail_w * 0.8), Vector2(kx - facing * 60.0, hy - 22.0 + tail_w * 0.5),
		]), Color(0.84, 0.30, 0.24))
		draw_rect(Rect2(kx - 26.0, hy - 28.0, 52.0, 16.0), body_col)
		draw_rect(Rect2(kx - 26.0, hy - 28.0, 52.0, 5.0), light)
		draw_rect(Rect2(kx - 24.0, hy - 16.0, 48.0, 4.0), dark)
		# 비늘 (3열 반복)
		for si in range(5):
			draw_rect(Rect2(kx - 20.0 + float(si) * 10.0, hy - 24.0 + float(si % 2) * 4.0, 6.0, 3.0), scale_col)
			draw_rect(Rect2(kx - 20.0 + float(si) * 10.0, hy - 17.0 + float((si + 1) % 2) * 3.0, 6.0, 2.0), scale_col.darkened(0.10))
		# 등지느러미
		for fi in range(4):
			var fx := kx - 16.0 + float(fi) * 11.0
			draw_colored_polygon(PackedVector2Array([Vector2(fx, hy - 28.0), Vector2(fx + 5.0, hy - 37.0), Vector2(fx + 10.0, hy - 28.0)]), Color(0.86, 0.32, 0.26))
		var leg_a := gallop * 5.0 if moving else 0.0
		draw_rect(Rect2(kx - 18.0 + leg_a, hy - 12.0, 6.0, 12.0), dark)
		draw_rect(Rect2(kx + 12.0 - leg_a, hy - 12.0, 6.0, 12.0), dark)
		draw_rect(Rect2(kx - 18.0 + leg_a, hy - 3.0, 8.0, 3.0), Color(0.86, 0.78, 0.44))
		draw_rect(Rect2(kx + 12.0 - leg_a, hy - 3.0, 8.0, 3.0), Color(0.86, 0.78, 0.44))
		# 목·머리
		draw_rect(Rect2(kx + facing * 20.0 - 5.0, hy - 44.0, 10.0, 18.0), body_col)
		draw_rect(Rect2(kx + facing * 18.0 - 4.0, hy - 42.0, 4.0, 12.0), scale_col)
		draw_rect(Rect2(kx + facing * 26.0 - 6.0, hy - 52.0, 15.0, 11.0), body_col)
		draw_rect(Rect2(kx + facing * 26.0 - 6.0, hy - 52.0, 15.0, 3.0), light)
		draw_rect(Rect2(kx + facing * 24.0 - 2.0, hy - 63.0, 4.0, 11.0), Color(0.96, 0.88, 0.52))
		draw_rect(Rect2(kx + facing * 32.0 - 2.0, hy - 61.0, 4.0, 10.0), Color(0.96, 0.88, 0.52))
		draw_rect(Rect2(kx + facing * 33.0 - 2.0, hy - 48.0, 4.0, 4.0), Color(1.0, 0.90, 0.36))
		draw_rect(Rect2(kx + facing * 39.0 - 2.0, hy - 46.0, 4.0, 3.0), dark)
		# 수염 (2줄, 흔들)
		var whisk := sin(anim_time * 5.0) * 3.0
		draw_line(Vector2(kx + facing * 38.0, hy - 46.0), Vector2(kx + facing * 52.0, hy - 42.0 + whisk), Color(0.86, 0.94, 0.96), 1.8)
		draw_line(Vector2(kx + facing * 36.0, hy - 43.0), Vector2(kx + facing * 48.0, hy - 36.0 - whisk), Color(0.86, 0.94, 0.96), 1.5)
		# 갈기 (목 뒤 붉은 갈기)
		draw_colored_polygon(PackedVector2Array([Vector2(kx + facing * 17.0, hy - 44.0), Vector2(kx + facing * 10.0, hy - 36.0), Vector2(kx + facing * 18.0, hy - 34.0)]), Color(0.80, 0.28, 0.24))
		draw_rect(Rect2(kx - 14.0, saddle_y - bob * 0.2, 28.0, 6.0), Color(0.58, 0.18, 0.20))
		draw_rect(Rect2(kx - 14.0, saddle_y - bob * 0.2, 28.0, 2.0), Color(0.94, 0.78, 0.34))
		draw_rect(Rect2(kx - 4.0, saddle_y - bob * 0.2, 8.0, 6.0), Color(0.86, 0.68, 0.28))
	elif mount_id == "haetae":
		# 해태: 비늘·갈기·뿔·방울·꼬리
		var body_col := Color(0.22, 0.62, 0.62)
		var dark := Color(0.14, 0.42, 0.46)
		var light := Color(0.42, 0.82, 0.78)
		var leg := gallop * 4.0 if moving else 0.0
		# 꼬리 (불꽃 모양)
		var tw := sin(anim_time * 4.5) * 4.0
		draw_colored_polygon(PackedVector2Array([Vector2(kx - facing * 26.0, hy - 24.0), Vector2(kx - facing * 42.0, hy - 32.0 + tw), Vector2(kx - facing * 36.0, hy - 18.0)]), Color(0.90, 0.46, 0.24))
		draw_rect(Rect2(kx - 24.0, hy - 26.0, 48.0, 16.0), body_col)
		draw_rect(Rect2(kx - 24.0, hy - 26.0, 48.0, 4.0), light)
		draw_rect(Rect2(kx - 24.0, hy - 13.0, 48.0, 3.0), dark)
		# 비늘 줄
		for si in range(4):
			draw_rect(Rect2(kx - 18.0 + float(si) * 11.0, hy - 21.0, 7.0, 3.0), light.darkened(0.16))
			draw_rect(Rect2(kx - 13.0 + float(si) * 11.0, hy - 16.0, 5.0, 2.0), dark.lightened(0.08))
		draw_rect(Rect2(kx - 20.0 + leg, hy - 10.0, 7.0, 10.0), dark)
		draw_rect(Rect2(kx + 14.0 - leg, hy - 10.0, 7.0, 10.0), dark)
		draw_rect(Rect2(kx - 20.0 + leg, hy - 3.0, 9.0, 3.0), Color(0.90, 0.78, 0.34))
		draw_rect(Rect2(kx + 14.0 - leg, hy - 3.0, 9.0, 3.0), Color(0.90, 0.78, 0.34))
		draw_rect(Rect2(kx + facing * 16.0 - 5.0, hy - 40.0, 11.0, 16.0), body_col)
		draw_rect(Rect2(kx + facing * 22.0 - 5.0, hy - 46.0, 13.0, 10.0), body_col)
		draw_rect(Rect2(kx + facing * 22.0 - 5.0, hy - 46.0, 13.0, 3.0), light)
		# 뿔 + 갈기
		draw_rect(Rect2(kx + facing * 24.0 - 2.0, hy - 57.0, 4.0, 11.0), Color(0.96, 0.82, 0.32))
		draw_rect(Rect2(kx + facing * 17.0 - 2.0, hy - 54.0, 3.0, 8.0), Color(0.90, 0.74, 0.28))
		draw_colored_polygon(PackedVector2Array([Vector2(kx + facing * 14.0, hy - 42.0), Vector2(kx + facing * 8.0, hy - 34.0), Vector2(kx + facing * 16.0, hy - 32.0)]), Color(0.90, 0.46, 0.24))
		draw_rect(Rect2(kx + facing * 28.0 - 2.0, hy - 43.0, 4.0, 4.0), Color(1.0, 0.92, 0.42))
		# 목 방울
		draw_circle(Vector2(kx + facing * 20.0, hy - 34.0), 3.5, Color(0.96, 0.82, 0.30))
		draw_rect(Rect2(kx - 14.0, saddle_y - bob * 0.2, 28.0, 6.0), Color(0.58, 0.18, 0.20))
		draw_rect(Rect2(kx - 14.0, saddle_y - bob * 0.2, 28.0, 2.0), Color(0.94, 0.78, 0.34))
	elif mount_id == "bull":
		# 황소: 넓은 어깨·굽은 뿔·코뚜레·두툼한 다리
		var bbody := Color(0.36, 0.30, 0.26)
		var bdark := Color(0.22, 0.18, 0.15)
		var blight := Color(0.50, 0.42, 0.34)
		var bleg := gallop * 3.0 if moving else 0.0
		var btw := sin(anim_time * 4.0) * 3.0
		draw_line(Vector2(kx - facing * 30.0, hy - 28.0), Vector2(kx - facing * 42.0, hy - 32.0 + btw), bdark, 3.0)
		draw_rect(Rect2(kx - 28.0, hy - 30.0, 56.0, 21.0), bbody)
		draw_rect(Rect2(kx - 28.0, hy - 30.0, 56.0, 5.0), blight)
		draw_rect(Rect2(kx - 28.0, hy - 14.0, 56.0, 3.0), bdark)
		draw_rect(Rect2(kx - 22.0, hy - 11.0, 8.0, 11.0), bdark)
		draw_rect(Rect2(kx - 12.0 + bleg, hy - 11.0, 8.0, 11.0), bdark)
		draw_rect(Rect2(kx + 8.0 - bleg, hy - 11.0, 8.0, 11.0), bdark)
		draw_rect(Rect2(kx + 18.0, hy - 11.0, 8.0, 11.0), bdark)
		draw_rect(Rect2(kx - 12.0 + bleg, hy - 3.0, 8.0, 3.0), Color(0.82, 0.78, 0.68))
		draw_rect(Rect2(kx + 8.0 - bleg, hy - 3.0, 8.0, 3.0), Color(0.82, 0.78, 0.68))
		draw_rect(Rect2(kx + facing * 22.0 - 8.0, hy - 44.0, 14.0, 18.0), bbody)
		draw_rect(Rect2(kx + facing * 28.0 - 8.0, hy - 50.0, 14.0, 11.0), bbody)
		draw_rect(Rect2(kx + facing * 28.0 - 8.0, hy - 50.0, 14.0, 3.0), blight)
		# 뿔
		draw_colored_polygon(PackedVector2Array([Vector2(kx + facing * 24.0, hy - 50.0), Vector2(kx + facing * 18.0, hy - 62.0), Vector2(kx + facing * 28.0, hy - 52.0)]), Color(0.88, 0.84, 0.72))
		draw_colored_polygon(PackedVector2Array([Vector2(kx + facing * 38.0, hy - 50.0), Vector2(kx + facing * 44.0, hy - 62.0), Vector2(kx + facing * 34.0, hy - 52.0)]), Color(0.88, 0.84, 0.72))
		draw_circle(Vector2(kx + facing * 40.0, hy - 43.0), 2.5, Color(0.84, 0.70, 0.32))
		draw_rect(Rect2(kx + facing * 36.0 - 2.0, hy - 46.0, 3.0, 3.0), Color(0.06, 0.05, 0.04))
		# 엽전 주머니 싣는 꾸러미
		draw_rect(Rect2(kx - 14.0, saddle_y - bob * 0.2 - 4.0, 30.0, 10.0), Color(0.74, 0.58, 0.24))
		draw_rect(Rect2(kx - 14.0, saddle_y - bob * 0.2 - 4.0, 30.0, 3.0), Color(0.94, 0.80, 0.36))
		draw_rect(Rect2(kx - 4.0, saddle_y - bob * 0.2 - 7.0, 10.0, 4.0), Color(0.60, 0.44, 0.18))
	elif mount_id == "noru":
		# 노루: 가느다란 몸·긴 귀·흰 점무늬·도약 자세
		var nbody := Color(0.62, 0.44, 0.28)
		var ndark := Color(0.42, 0.28, 0.18)
		var nlight := Color(0.82, 0.68, 0.50)
		var nleg := gallop * 7.0 if moving else 0.0
		draw_rect(Rect2(kx - 22.0, hy - 26.0, 44.0, 12.0), nbody)
		draw_rect(Rect2(kx - 22.0, hy - 26.0, 44.0, 3.0), nlight)
		for di in range(3):
			draw_circle(Vector2(kx - 12.0 + float(di) * 12.0, hy - 20.0), 2.0, Color(0.96, 0.92, 0.82))
		draw_rect(Rect2(kx - 16.0 + nleg * 0.7, hy - 14.0, 4.0, 14.0), ndark)
		draw_rect(Rect2(kx - 8.0 - nleg * 0.7, hy - 14.0, 4.0, 14.0), ndark)
		draw_rect(Rect2(kx + 10.0 + nleg * 0.7, hy - 14.0, 4.0, 14.0), ndark)
		draw_rect(Rect2(kx + 16.0 - nleg * 0.7, hy - 14.0, 4.0, 14.0), ndark)
		draw_rect(Rect2(kx + facing * 16.0 - 4.0, hy - 42.0, 8.0, 18.0), nbody)
		draw_rect(Rect2(kx + facing * 22.0 - 5.0, hy - 48.0, 12.0, 9.0), nbody)
		draw_colored_polygon(PackedVector2Array([Vector2(kx + facing * 20.0, hy - 48.0), Vector2(kx + facing * 16.0, hy - 62.0), Vector2(kx + facing * 24.0, hy - 49.0)]), ndark)
		draw_colored_polygon(PackedVector2Array([Vector2(kx + facing * 28.0, hy - 48.0), Vector2(kx + facing * 32.0, hy - 62.0), Vector2(kx + facing * 32.0, hy - 48.0)]), ndark)
		draw_rect(Rect2(kx + facing * 30.0 - 2.0, hy - 44.0, 3.0, 3.0), Color(0.06, 0.05, 0.04))
		draw_circle(Vector2(kx - facing * 22.0, hy - 24.0), 3.0, nlight)
		draw_rect(Rect2(kx - 12.0, saddle_y - bob * 0.2, 24.0, 5.0), Color(0.36, 0.46, 0.30))
		draw_rect(Rect2(kx - 12.0, saddle_y - bob * 0.2, 24.0, 2.0), Color(0.86, 0.80, 0.42))
	elif mount_id == "tiger":
		# 호랑이: 주황 줄무늬·긴 꼬리·굵은 발
		var tbody := Color(0.86, 0.52, 0.20)
		var tdark := Color(0.20, 0.14, 0.10)
		var tlight := Color(0.96, 0.86, 0.72)
		var tleg := gallop * 5.0 if moving else 0.0
		var ttw := sin(anim_time * 5.0) * 5.0
		draw_line(Vector2(kx - facing * 28.0, hy - 26.0), Vector2(kx - facing * 46.0, hy - 34.0 + ttw), tbody, 4.0)
		draw_line(Vector2(kx - facing * 38.0, hy - 30.0 + ttw * 0.6), Vector2(kx - facing * 46.0, hy - 34.0 + ttw), tdark, 2.0)
		draw_rect(Rect2(kx - 26.0, hy - 28.0, 52.0, 17.0), tbody)
		draw_rect(Rect2(kx - 26.0, hy - 14.0, 52.0, 4.0), tlight)
		for si in range(5):
			draw_rect(Rect2(kx - 22.0 + float(si) * 10.0, hy - 26.0, 3.0, 10.0), tdark)
		draw_rect(Rect2(kx - 20.0 + tleg, hy - 12.0, 7.0, 12.0), tbody)
		draw_rect(Rect2(kx - 12.0 - tleg, hy - 12.0, 7.0, 12.0), tbody)
		draw_rect(Rect2(kx + 8.0 + tleg, hy - 12.0, 7.0, 12.0), tbody)
		draw_rect(Rect2(kx + 14.0 - tleg, hy - 12.0, 7.0, 12.0), tbody)
		draw_rect(Rect2(kx + facing * 18.0 - 6.0, hy - 46.0, 12.0, 20.0), tbody)
		draw_rect(Rect2(kx + facing * 24.0 - 7.0, hy - 54.0, 16.0, 12.0), tbody)
		draw_rect(Rect2(kx + facing * 24.0 - 7.0, hy - 54.0, 16.0, 3.0), tlight)
		draw_rect(Rect2(kx + facing * 34.0 - 2.0, hy - 50.0, 4.0, 4.0), Color(0.96, 0.90, 0.44))
		draw_rect(Rect2(kx + facing * 24.0 - 2.0, hy - 60.0, 8.0, 7.0), tbody)
		draw_rect(Rect2(kx + facing * 24.0 - 2.0, hy - 58.0, 8.0, 2.0), tdark)
		draw_rect(Rect2(kx - 14.0, saddle_y - bob * 0.2, 26.0, 6.0), Color(0.50, 0.16, 0.18))
		draw_rect(Rect2(kx - 14.0, saddle_y - bob * 0.2, 26.0, 2.0), Color(0.94, 0.78, 0.34))
	else:
		# 조랑말: 갈기·꼬리·안장 문양·말굽
		var body_col := Color(0.48, 0.32, 0.20)
		var dark := Color(0.32, 0.21, 0.13)
		var light := Color(0.64, 0.45, 0.28)
		var leg := gallop * 5.0 if moving else 0.0
		# 꼬리 (흔들)
		var tw2 := sin(anim_time * 5.0 + gallop) * 4.0
		draw_colored_polygon(PackedVector2Array([Vector2(kx - facing * 26.0, hy - 24.0), Vector2(kx - facing * 40.0, hy - 32.0 + tw2 * 0.4), Vector2(kx - facing * 36.0, hy - 14.0 + tw2 * 0.6), Vector2(kx - facing * 24.0, hy - 14.0)]), dark)
		draw_rect(Rect2(kx - 24.0, hy - 26.0, 48.0, 15.0), body_col)
		draw_rect(Rect2(kx - 24.0, hy - 26.0, 48.0, 4.0), light)
		draw_rect(Rect2(kx - 24.0, hy - 13.0, 48.0, 3.0), dark)
		draw_rect(Rect2(kx - 20.0, hy - 12.0, 5.0, 12.0), dark)
		draw_rect(Rect2(kx - 12.0 + leg, hy - 12.0, 5.0, 12.0), dark)
		draw_rect(Rect2(kx + 12.0 - leg, hy - 12.0, 5.0, 12.0), dark)
		draw_rect(Rect2(kx + 16.0, hy - 12.0, 5.0, 12.0), dark)
		draw_rect(Rect2(kx - 12.0 + leg, hy - 2.0, 5.0, 2.0), Color(0.78, 0.76, 0.70))
		draw_rect(Rect2(kx + 12.0 - leg, hy - 2.0, 5.0, 2.0), Color(0.78, 0.76, 0.70))
		draw_rect(Rect2(kx + facing * 17.0 - 5.0, hy - 42.0, 10.0, 18.0), body_col)
		draw_rect(Rect2(kx + facing * 17.0 - 5.0, hy - 42.0, 4.0, 18.0), light)
		draw_rect(Rect2(kx + facing * 24.0 - 5.0, hy - 48.0, 13.0, 10.0), body_col)
		draw_rect(Rect2(kx + facing * 24.0 - 5.0, hy - 48.0, 13.0, 3.0), light)
		draw_rect(Rect2(kx + facing * 22.0 - 4.0, hy - 53.0, 4.0, 6.0), dark)
		draw_rect(Rect2(kx + facing * 16.0 - 4.0, hy - 44.0, 4.0, 12.0), dark)
		draw_rect(Rect2(kx + facing * 29.0 - 2.0, hy - 45.0, 3.0, 3.0), Color(0.08, 0.06, 0.05))
		draw_rect(Rect2(kx + facing * 33.0 - 2.0, hy - 41.0, 4.0, 2.0), light)
		# 갈기 (목 뒤 3가닥 흔들림)
		for mi in range(3):
			var mf := sin(anim_time * 7.0 + float(mi) * 0.8) * 2.0
			draw_colored_polygon(PackedVector2Array([Vector2(kx + facing * (15.0 - float(mi) * 2.0), hy - 46.0 + float(mi) * 4.0), Vector2(kx + facing * (7.0 - float(mi) * 2.0), hy - 40.0 + float(mi) * 4.0 + mf), Vector2(kx + facing * 15.0, hy - 38.0 + float(mi) * 4.0)]), dark)
		# 안장 + 문양 + 굴레
		draw_rect(Rect2(kx - 14.0, saddle_y - bob * 0.2, 28.0, 6.0), Color(0.58, 0.18, 0.20))
		draw_rect(Rect2(kx - 14.0, saddle_y - bob * 0.2, 28.0, 2.0), Color(0.94, 0.78, 0.34))
		draw_rect(Rect2(kx - 5.0, saddle_y - bob * 0.2 + 2.0, 10.0, 4.0), Color(0.94, 0.78, 0.34))
		draw_line(Vector2(kx + facing * 17.0, hy - 40.0), Vector2(kx + facing * 27.0, hy - 45.0), Color(0.18, 0.12, 0.08), 1.5)


# =========================================================
# Sprint 24: 8) 밤에 세자가 들어 올리는 횃불 (불꽃 흰들림 + 빛 반경 + 해태 패시브 합산)
# =========================================================
func is_prince_torch_lit() -> bool:
	if not game_started:
		return false
	if phase == Phase.NIGHT:
		return true
	if phase == Phase.DUSK_WARNING and phase_timer <= float(balance.get_value("prince_torch", "dusk_lead_sec", 6.0)):
		return true
	return false


func get_prince_torch_light_radius() -> float:
	if not is_prince_torch_lit():
		return 0.0
	var r := float(balance.get_value("prince_torch", "light_radius", 190.0))
	if current_mount == "haetae":
		var hp_r := float(balance.get_value("prince_torch", "haetae_passive_radius", float(_mount_cfg("haetae").get("night_light_radius", 260.0))))
		r += hp_r
	return r


func get_prince_torch_hand_pos() -> Vector2:
	# 횃불을 든 손 위치 (탈것·방향·자세에 맞춰 보정)
	var pt: Dictionary = balance.data.get("prince_torch", {}) if balance.data.get("prince_torch", {}) is Dictionary else {}
	var facing := 1.0 if king_facing >= 0.0 else -1.0
	var bob := 0.0
	if king_moving:
		bob = absf(sin(ride_cycle)) * 2.2
	else:
		bob = sin(anim_time * 2.2) * 0.8
	var body_y := ground_y - 30.0 - bob
	var lifts_v: Variant = pt.get("mount_hand_lift", {})
	var lift := 0.0
	if lifts_v is Dictionary:
		lift = float((lifts_v as Dictionary).get(current_mount, 0.0))
	var hx := king_x + facing * float(pt.get("hand_forward_px", 15.0))
	var hy := body_y - float(pt.get("hand_lift_px", 22.0)) - lift
	return Vector2(hx, hy)


func get_prince_torch_flicker(t: float = -1.0) -> float:
	var tt := anim_time if t < 0.0 else t
	var sp := float(balance.get_value("prince_torch", "flicker_speed", 12.0))
	return sin(tt * sp) * 2.2 + sin(tt * sp * 1.9 + 1.3) * 1.1


func get_prince_torch_light_level(t: float = -1.0) -> float:
	if not is_prince_torch_lit():
		return 0.0
	var tt := anim_time if t < 0.0 else t
	var sp := float(balance.get_value("prince_torch", "flicker_speed", 12.0))
	return clampf(0.74 + 0.18 * sin(tt * sp) + 0.08 * sin(tt * sp * 2.3 + 0.7), 0.0, 1.0)


func get_prince_torch_flame_height() -> float:
	if not is_prince_torch_lit():
		return 0.0
	return float(balance.get_value("prince_torch", "flame_height", 17.0)) * (0.86 + 0.20 * get_prince_torch_light_level())


func _draw_prince_torch_light() -> void:
	if not is_prince_torch_lit():
		return
	var r := get_prince_torch_light_radius()
	var lvl := get_prince_torch_light_level()
	var la := float(balance.get_value("prince_torch", "light_alpha", 0.14))
	var cpos := Vector2(king_x, ground_y - 40.0)
	# 따뜻한 빛 반경 (3겹 halo — 해태 탑승 시 +260px 합산된 반경)
	draw_circle(cpos, r * (1.04 + 0.03 * lvl), Color(1.0, 0.72, 0.32, la * 0.36 * lvl))
	draw_circle(cpos, r * 0.68, Color(1.0, 0.76, 0.36, la * 0.60 * lvl))
	draw_circle(cpos, r * 0.36, Color(1.0, 0.84, 0.46, la * 0.92 * lvl))
	# 지면 빛 웅덩이
	var gw := clampf(r * 0.72, 90.0, 420.0)
	draw_rect(Rect2(king_x - gw, ground_y - 4.0, gw * 2.0, 6.0), Color(1.0, 0.78, 0.40, 0.14 * lvl))


func _draw_prince_torch(offset: Vector2 = Vector2.ZERO) -> void:
	var hand := get_prince_torch_hand_pos() + offset
	var facing := 1.0 if king_facing >= 0.0 else -1.0
	var lit := is_prince_torch_lit()
	# 손 + 횃불 자루 (기울기)
	var top := hand + Vector2(facing * 4.0, -16.0)
	draw_line(Vector2(hand.x - facing * 4.0, hand.y + 2.0), top, Color(0.34, 0.22, 0.12), 4.0)
	draw_line(Vector2(hand.x - facing * 4.0, hand.y + 2.0), top, Color(0.52, 0.34, 0.18), 2.0)
	draw_rect(Rect2(hand.x - 4.0, hand.y - 2.0, 8.0, 7.0), Color(0.95, 0.82, 0.68))
	# 횃대 머리 (천 감은 부분)
	draw_rect(Rect2(top.x - 4.5, top.y - 5.0, 9.0, 8.0), Color(0.30, 0.24, 0.18))
	draw_rect(Rect2(top.x - 4.5, top.y - 4.0, 9.0, 2.0), Color(0.56, 0.40, 0.20))
	if not lit:
		# 낮에는 꺼진 횃불 (불꽃·빛 없음)
		draw_rect(Rect2(top.x - 2.0, top.y - 7.0, 4.0, 3.0), Color(0.16, 0.14, 0.12))
		return
	var lvl := get_prince_torch_light_level()
	var fl := get_prince_torch_flicker()
	var fh := get_prince_torch_flame_height()
	var ty := top.y - 5.0
	# 불꽃 주변 발광
	draw_circle(Vector2(top.x, ty - fh * 0.5), 26.0 + 4.0 * lvl, Color(1.0, 0.62, 0.22, 0.10 * lvl))
	draw_circle(Vector2(top.x, ty - fh * 0.5), 15.0 + 2.0 * lvl, Color(1.0, 0.78, 0.36, 0.18 * lvl))
	# 흔들리는 불꽃 3겹
	draw_colored_polygon(PackedVector2Array([
		Vector2(top.x - 6.0, ty), Vector2(top.x - 2.5 + fl * 0.4, ty - fh * 0.62),
		Vector2(top.x + fl * 0.7, ty - fh), Vector2(top.x + 3.2 + fl * 0.3, ty - fh * 0.58), Vector2(top.x + 6.0, ty),
	]), Color(0.98, 0.46, 0.16, 0.95))
	draw_colored_polygon(PackedVector2Array([
		Vector2(top.x - 3.6, ty), Vector2(top.x + fl * 0.4, ty - fh * 0.68), Vector2(top.x + 3.6, ty),
	]), Color(1.0, 0.76, 0.30, 0.98))
	draw_colored_polygon(PackedVector2Array([
		Vector2(top.x - 1.8, ty), Vector2(top.x + fl * 0.2, ty - fh * 0.42), Vector2(top.x + 1.8, ty),
	]), Color(1.0, 0.94, 0.68, 1.0))
	# 불티 2개
	for e in range(2):
		var et := fmod(anim_time * 1.4 + float(e) * 0.5, 1.0)
		draw_rect(Rect2(top.x - 3.0 + float(e) * 6.0 + sin(anim_time * 5.0) * 3.0, ty - fh - et * 22.0, 2.0, 2.0), Color(1.0, 0.72, 0.32, (1.0 - et) * 0.8))


func _draw_crown_prince_and_mount_code() -> void:
	var kx := king_x
	var gy := ground_y
	var facing := 1.0 if king_facing >= 0.0 else -1.0
	var moving := king_moving
	var gallop := sin(ride_cycle)
	var bob := (absf(gallop) * 2.2) if moving else sin(anim_time * 2.2) * 0.8
	var saddle_y := gy - 30.0
	var hy := gy - bob * 0.35
	# Sprint 33 가독성: 접지 그림자 + 표시 배율 115% (세자·탈것 함께)
	_draw_char_shadow(kx, 34.0 * READ_PRINCE_SCALE, gy, 4.0)
	_char_tf_begin(kx, gy, READ_PRINCE_SCALE)

	_draw_mount_sprite(current_mount, kx, gy, facing, moving, ride_cycle)

	# ---------------- Crown Prince (세자) riding pose ----------------
	var body_y := gy - 30.0 - bob
	# 세자 몸통+머리 외곽선 (탈것 위에 얹힌 세자 실루엣을 또렷하게)
	var flutter := sin(anim_time * (10.0 if moving else 2.4)) * (4.0 if moving else 1.5)
	var cape_x0 := kx - facing * 8.0
	# 망토 3겹 (겉·안·주름)
	draw_colored_polygon(PackedVector2Array([
		Vector2(cape_x0, body_y - 27.0),
		Vector2(cape_x0 - facing * (18.0 + flutter * 0.5), body_y - 12.0 + flutter),
		Vector2(cape_x0 - facing * (14.0 + flutter), body_y + 13.0),
		Vector2(cape_x0, body_y + 2.0),
	]), Color(0.07, 0.10, 0.24))
	draw_colored_polygon(PackedVector2Array([
		Vector2(cape_x0, body_y - 23.0),
		Vector2(cape_x0 - facing * (10.0 + flutter * 0.3), body_y - 9.0 + flutter * 0.6),
		Vector2(cape_x0 - facing * 7.0, body_y + 4.0),
		Vector2(cape_x0, body_y - 2.0),
	]), Color(0.10, 0.18, 0.46))
	draw_line(Vector2(cape_x0 - facing * 4.0, body_y - 22.0), Vector2(cape_x0 - facing * (11.0 + flutter * 0.4), body_y + 8.0), Color(0.24, 0.36, 0.70), 1.5)
	# 먼 쪽 다리
	draw_rect(Rect2(kx + facing * 6.0 - 3.0, body_y + 2.0, 6.0, 16.0), Color(0.09, 0.12, 0.24))
	draw_rect(Rect2(kx + facing * 6.0 - 4.0, body_y + 16.0, 8.0, 5.0), Color(0.07, 0.07, 0.09))
	# 도포 몸통 (쪽빛) + 명암·주름
	# Sprint 33 가독성: 세자 = 선명한 청 도포(명도 차 확대) + 흰 동정깃 + 금관
	draw_rect(Rect2(kx - 11.0, body_y - 27.0, 22.0, 29.0), _read_char_col(Color(0.14, 0.30, 0.66)))
	draw_rect(Rect2(kx - 11.0, body_y - 27.0, 5.0, 29.0), _read_char_col(Color(0.08, 0.16, 0.44)))
	draw_rect(Rect2(kx + 4.0, body_y - 25.0, 6.0, 21.0), _read_char_col(Color(0.28, 0.48, 0.84)))
	draw_line(Vector2(kx - facing * 2.0, body_y - 24.0), Vector2(kx - facing * 2.0, body_y + 1.0), Color(0.06, 0.12, 0.36, 0.8), 1.5)
	draw_line(Vector2(kx + facing * 5.0, body_y - 20.0), Vector2(kx + facing * 7.0, body_y + 1.0), _read_char_col(Color(0.36, 0.56, 0.92)), 1.2)
	# 흰 동정깃 (V) — 크게
	draw_rect(Rect2(kx + facing * 3.0 - 3.0, body_y - 28.0, 6.0, 5.0), _read_char_col(Color(0.98, 0.97, 0.92)))
	draw_rect(Rect2(kx + facing * 1.0 - 2.0, body_y - 24.0, 4.0, 6.0), _read_char_col(Color(0.98, 0.97, 0.92)))
	# 세자 보 (금테 + 쪽빛 둥근 흉배)
	draw_circle(Vector2(kx + facing * 2.0, body_y - 15.0), 4.5, Color(0.95, 0.80, 0.36))
	draw_circle(Vector2(kx + facing * 2.0, body_y - 15.0), 2.6, Color(0.20, 0.40, 0.70))
	draw_circle(Vector2(kx + facing * 2.0, body_y - 15.0), 1.0, Color(0.98, 0.92, 0.60))
	# 옥대 (옥 + 금고리)
	draw_rect(Rect2(kx - 11.0, body_y - 3.0, 22.0, 3.0), _read_char_col(Color(0.76, 0.92, 0.84)))
	draw_rect(Rect2(kx + facing * 4.0 - 2.0, body_y - 4.0, 4.0, 5.0), Color(0.95, 0.80, 0.36))
	draw_rect(Rect2(kx - facing * 7.0, body_y - 4.0, 3.0, 4.0), Color(0.56, 0.78, 0.68))
	# 가까운 쪽 다리 + 부츠
	draw_rect(Rect2(kx - facing * 2.0 - 4.0, body_y + 2.0, 8.0, 14.0), _read_char_col(Color(0.10, 0.22, 0.58)))
	draw_rect(Rect2(kx - facing * 2.0 - 5.0, body_y + 14.0, 10.0, 5.0), Color(0.07, 0.07, 0.09))
	draw_rect(Rect2(kx - facing * 2.0 - 5.0, body_y + 14.0, 10.0, 2.0), Color(0.28, 0.28, 0.32))
	# 고삐 잡은 팔
	draw_rect(Rect2(kx + facing * 8.0 - 3.0, body_y - 23.0, 10.0, 5.0), _read_char_col(Color(0.16, 0.34, 0.72)))
	draw_rect(Rect2(kx + facing * 16.0 - 2.0, body_y - 22.0, 4.0, 4.0), Color(0.95, 0.82, 0.68))
	draw_line(Vector2(kx + facing * 18.0, body_y - 20.0), Vector2(kx + facing * 28.0, hy - 44.0), Color(0.16, 0.12, 0.08), 1.5)
	# Sprint 24: 손에 든 횃불 (밤이면 불꽃·빛, 낮에는 꺼진 자루)
	_draw_prince_torch()
	# 머리
	draw_rect(Rect2(kx - 6.0, body_y - 38.0, 13.0, 11.0), Color(0.95, 0.82, 0.68))
	draw_rect(Rect2(kx - 6.0, body_y - 38.0, 4.0, 11.0), Color(0.80, 0.66, 0.54))
	draw_rect(Rect2(kx + facing * 4.0 - 3.0, body_y - 34.0, 3.0, 3.0), Color(0.10, 0.08, 0.08))
	draw_rect(Rect2(kx + facing * 5.0 - 4.0, body_y - 34.0, 5.0, 1.0), Color(0.16, 0.12, 0.10))
	# 익선관: 검은 관 + 양쪽 날개 + 금관(넓은 금띠·금 날개 끝·옥 장식) + 비녀
	draw_rect(Rect2(kx - 7.0, body_y - 45.0, 15.0, 8.0), Color(0.08, 0.10, 0.20))
	draw_rect(Rect2(kx - 7.0, body_y - 45.0, 15.0, 2.6), _read_char_col(Color(0.62, 0.66, 0.74)))
	draw_colored_polygon(PackedVector2Array([
		Vector2(kx - facing * 6.0, body_y - 41.0),
		Vector2(kx - facing * 14.0, body_y - 52.0),
		Vector2(kx - facing * 3.0, body_y - 43.0),
	]), Color(0.16, 0.18, 0.30))
	draw_colored_polygon(PackedVector2Array([
		Vector2(kx - facing * 1.0, body_y - 42.0),
		Vector2(kx - facing * 9.0, body_y - 55.0),
		Vector2(kx + facing * 1.0, body_y - 44.0),
	]), Color(0.16, 0.18, 0.30))
	draw_rect(Rect2(kx - 7.0, body_y - 43.4, 15.0, 3.2), _read_char_col(Color(1.0, 0.86, 0.34)))
	draw_rect(Rect2(kx - 7.0, body_y - 43.4, 15.0, 1.2), _read_char_col(Color(1.0, 0.96, 0.66)))
	draw_rect(Rect2(kx - 9.0, body_y - 43.4, 3.0, 2.6), _read_char_col(Color(1.0, 0.90, 0.46)))
	draw_rect(Rect2(kx + 6.0, body_y - 43.4, 3.0, 2.6), _read_char_col(Color(1.0, 0.90, 0.46)))
	draw_rect(Rect2(kx - 1.6, body_y - 42.8, 3.2, 2.0), _read_char_col(Color(0.36, 0.76, 0.60)))
	_draw_char_rim(kx, body_y - 45.3, 7.2)
	_draw_char_shoulder_rim(kx, body_y - 27.0, 11.0, 5.0)
	# 보호 부적 오라
	if has_protection_talisman:
		draw_circle(Vector2(kx, body_y - 16.0), 42.0, Color(0.45, 0.95, 0.80, 0.14 + 0.03 * sin(anim_time * 4.0)))
		draw_arc(Vector2(kx, body_y - 16.0), 34.0, 0.0, TAU, 24, Color(0.60, 1.0, 0.86, 0.22), 1.5)
	# 어보 (등 뒤 금빛 괘)
	if has_royal_seal:
		draw_rect(Rect2(kx - facing * 14.0 - 4.0, body_y - 20.0, 8.0, 10.0), Color(1.0, 0.92, 0.32))
		draw_rect(Rect2(kx - facing * 14.0 - 2.0, body_y - 17.0, 4.0, 4.0), Color(0.86, 0.30, 0.24))
	else:
		draw_circle(Vector2(kx, body_y - 16.0), 30.0, Color(0.20, 0.10, 0.10, 0.18))
	_draw_scaled_nameplate(kx, gy, body_y - 56.0, "주머니 가득" if is_pouch_full() else "세자", Color(1.0, 0.46, 0.42) if is_pouch_full() else Color(0.78, 0.90, 1.0))
	# 탈것 기력 바 (회복 지점에서 반짝)
	var st_ratio := clampf(mount_stamina / maxf(1.0, mount_max_stamina), 0.0, 1.0)
	draw_rect(Rect2(kx - 22.0, body_y - 70.0, 44.0, 5.0), Color(0.08, 0.08, 0.10, 0.78))
	draw_rect(Rect2(kx - 22.0, body_y - 70.0, 44.0 * st_ratio, 5.0), Color(0.52, 0.92, 0.86) if _get_near_stamina_spot() != -1 else Color(0.58, 0.74, 0.94))
	if _get_near_stamina_spot() != -1 and mount_stamina < mount_max_stamina:
		draw_circle(Vector2(kx, body_y - 12.0), 36.0, Color(0.56, 1.0, 0.72, 0.10 + 0.04 * sin(anim_time * 8.0)))
	# 엽전 더미
	var stack_n := mini(6, int(ceil(float(king_coins) / 3.0)))
	for si in range(stack_n):
		_draw_yeopjeon(Vector2(kx - 26.0, body_y - 14.0 - float(si) * 6.0), 4.5)
	# Sprint 18: 속도 3단계 표시 (걷기·달리기·전력질주 핍 3칸) + 전력질주 속도선
	var tier_now := speed_tier if moving else 0
	var tier_cols: Array = [Color(0.64, 0.76, 0.86), Color(0.52, 0.88, 0.98), Color(1.0, 0.72, 0.30)]
	for ti in range(3):
		var pip_x := kx - 10.0 + float(ti) * 10.0
		var pip_y := body_y - 84.0
		if moving and ti <= tier_now:
			draw_circle(Vector2(pip_x, pip_y), 3.6, tier_cols[ti])
		else:
			draw_arc(Vector2(pip_x, pip_y), 3.2, 0.0, TAU, 10, Color(0.60, 0.66, 0.74, 0.55), 1.2)
	if moving and tier_now == 2:
		for si in range(4):
			var ly := gy - 26.0 - float(si) * 9.0
			var lx := kx - facing * (46.0 + float(si % 2) * 10.0 + sin(anim_time * 18.0 + float(si)) * 4.0)
			draw_line(Vector2(lx, ly), Vector2(lx - facing * 26.0, ly), Color(0.92, 0.96, 1.0, 0.55), 2.0)
	# Sprint 18: 지침(헥헥) — 땀방울 + '헉… 헉…' 말풍선
	if stamina_tired:
		var pant := sin(anim_time * 9.0) * 2.0
		_draw_scaled_nameplate(kx, gy, body_y - 100.0, "헉… 헉…", Color(1.0, 0.62, 0.42))
		for di in range(3):
			var dlx := kx + facing * (18.0 + float(di) * 7.0) + sin(anim_time * 7.0 + float(di)) * 3.0
			var dly := body_y - 40.0 - float(di) * 7.0 - fmod(anim_time * 30.0 + float(di) * 9.0, 14.0) + pant
			draw_circle(Vector2(dlx, dly), 2.4, Color(0.62, 0.86, 1.0, 0.85))
	# Sprint 18: 터치 드래그 임계 표시 — 누른 지점 기준 70px(걷기) / 190px(달리기) 눈금과 현재 끌기 위치
	_char_tf_end()
	if pointer_held:
		var vw18 := get_viewport_rect().size.x if get_viewport() != null else 1280.0
		var cam_wx: float = cam.position.x if cam != null else king_x
		var origin_wx := cam_wx + (pointer_press_origin.x - vw18 * 0.5)
		var cur_wx := cam_wx + (pointer_screen_pos.x - vw18 * 0.5)
		var gy_line := gy - 5.0
		for thr_pair in [[70.0, Color(0.62, 0.86, 1.0, 0.40)], [190.0, Color(1.0, 0.74, 0.34, 0.40)]]:
			var thr_d := float(thr_pair[0])
			var thr_c: Color = thr_pair[1]
			draw_line(Vector2(origin_wx, gy_line), Vector2(origin_wx + thr_d, gy_line), thr_c, 2.5)
			draw_line(Vector2(origin_wx, gy_line), Vector2(origin_wx - thr_d, gy_line), thr_c, 2.5)
			draw_line(Vector2(origin_wx + thr_d, gy_line - 6.0), Vector2(origin_wx + thr_d, gy_line + 6.0), thr_c, 2.5)
			draw_line(Vector2(origin_wx - thr_d, gy_line - 6.0), Vector2(origin_wx - thr_d, gy_line + 6.0), thr_c, 2.5)
		draw_circle(Vector2(origin_wx, gy_line), 5.0, Color(1.0, 1.0, 1.0, 0.55))
		draw_line(Vector2(origin_wx, gy_line), Vector2(cur_wx, gy_line), Color(1.0, 0.92, 0.5, 0.85), 3.0)
		_draw_nameplate(cur_wx, gy_line - 18.0, ["걷기", "달리기", "전력질주"][clampi(int(speed_tier), 0, 2)], Color(1.0, 0.94, 0.66))
	_char_tf_end()


func _draw_hidden_shrine() -> void:
	if hidden_shrine.is_empty():
		return
	var sx := float(hidden_shrine["x"])
	var gy := ground_y
	var opened := bool(hidden_shrine.get("opened", false))
	# Sprint 33: 접지 그림자 + 외곽선 + 근접 펄스
	_draw_char_shadow(sx, 30.0, gy, 3.2)
	_draw_interact_pulse(sx, gy - 2.0, 24.0, Color(1.0, 0.92, 0.70))
	# small stone altar + roofed shrine
	draw_rect(Rect2(sx - 26.0, gy - 10.0, 52.0, 10.0), Color(0.46, 0.44, 0.42))
	draw_rect(Rect2(sx - 18.0, gy - 40.0, 36.0, 30.0), Color(0.52, 0.44, 0.36) if not opened else Color(0.60, 0.54, 0.42))
	draw_rect(Rect2(sx - 10.0, gy - 32.0, 20.0, 22.0), Color(0.18, 0.14, 0.12))
	draw_rect(Rect2(sx - 28.0, gy - 52.0, 56.0, 12.0), Color(0.24, 0.26, 0.32))
	draw_rect(Rect2(sx - 18.0, gy - 60.0, 36.0, 8.0), Color(0.28, 0.30, 0.36))
	# Sprint 31 (39번): 사당 처마 단청 띠 + 금빛 처마 끝
	var shd := _s31_static_dim()
	_draw_dancheong_eave(sx - 26.0, gy - 43.0, 52.0, shd)
	draw_rect(Rect2(sx - 32.0, gy - 54.0, 5.0, 4.0), Color(0.94 * shd, 0.78 * shd, 0.34 * shd, 0.95))
	draw_rect(Rect2(sx + 27.0, gy - 54.0, 5.0, 4.0), Color(0.94 * shd, 0.78 * shd, 0.34 * shd, 0.95))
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
	_draw_char_shadow(dx, 30.0, gy, 3.0)
	_draw_interact_pulse(dx, gy - 2.0, 24.0, Color(1.0, 0.86, 0.62))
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


# =========================================================
# Sprint 13: 드로잉 — 보부상 말풍선 · 랜드마크 · 조선소/배 · 탈것 제단 · 이정표 · 수면 · 횃불 · 비
# =========================================================
func _draw_peddler_bubble(ped_x: float) -> void:
	if peddler.is_empty():
		return
	var line1 := get_peddler_bubble_text()
	if line1 == "":
		return
	var line2 := "오늘 %d/%d회 남음 · 기대 %.2f엽전" % [get_peddler_remaining_today(), int(peddler.get("daily_limit", 3)), get_peddler_expected_value()]
	var fs := 13
	var w1 := KOREAN_FONT.get_string_size(line1, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var w2 := KOREAN_FONT.get_string_size(line2, HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 1).x
	var bw := maxf(w1 + 24.0, w2 + 24.0)
	var bh := 44.0
	var bx := ped_x - bw * 0.5
	var by := ground_y - 132.0
	draw_rect(Rect2(bx, by, bw, bh), Color(0.10, 0.08, 0.14, 0.90))
	draw_rect(Rect2(bx, by, bw, bh), Color(1.0, 0.86, 0.46, 0.92), false, 2.0)
	draw_colored_polygon(PackedVector2Array([
		Vector2(ped_x - 8.0, by + bh), Vector2(ped_x + 8.0, by + bh), Vector2(ped_x, by + bh + 10.0),
	]), Color(0.10, 0.08, 0.14, 0.90))
	draw_string(KOREAN_FONT, Vector2(bx + 12.0, by + 18.0), line1, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 0.94, 0.72))
	draw_string(KOREAN_FONT, Vector2(bx + 12.0, by + 36.0), line2, HORIZONTAL_ALIGNMENT_LEFT, -1, fs - 1, Color(0.86, 0.92, 0.98))


func _draw_landmarks() -> void:
	var gy := ground_y
	for lm in landmarks:
		var lx := float(lm["x"])
		if not _is_in_draw_view(lx, 200.0):
			continue
		var opened := bool(lm.get("opened", false))
		var lid := str(lm.get("id", ""))
		match lid:
			"ruins":
				# 무너진 봉수대 폐허
				draw_rect(Rect2(lx - 36.0, gy - 10.0, 72.0, 10.0), Color(0.40, 0.37, 0.34))
				draw_rect(Rect2(lx - 28.0, gy - 46.0, 22.0, 36.0), Color(0.48, 0.45, 0.42))
				draw_rect(Rect2(lx - 6.0, gy - 28.0, 20.0, 18.0), Color(0.42, 0.39, 0.36))
				draw_rect(Rect2(lx + 18.0, gy - 18.0, 14.0, 8.0), Color(0.38, 0.35, 0.32))
				draw_rect(Rect2(lx - 12.0, gy - 62.0, 5.0, 16.0), Color(0.34, 0.26, 0.16))
				draw_rect(Rect2(lx - 18.0, gy - 64.0, 16.0, 4.0), Color(0.30, 0.22, 0.14))
				draw_rect(Rect2(lx + 4.0, gy - 40.0, 16.0, 4.0), Color(0.36, 0.42, 0.24))
				if opened:
					draw_circle(Vector2(lx, gy - 34.0), 30.0, Color(1.0, 0.82, 0.40, 0.16 + 0.04 * sin(anim_time * 4.0)))
					draw_rect(Rect2(lx - 4.0, gy - 32.0, 8.0, 8.0), Color(1.0, 0.90, 0.44))
				else:
					draw_circle(Vector2(lx + 22.0, gy - 44.0 + sin(anim_time * 2.6) * 4.0), 3.5, Color(0.72, 1.0, 0.72))
				_draw_nameplate(lx, gy - 74.0, str(lm["label"]) + ("(완료)" if opened else "(%d)" % int(lm["cost"])), Color(1.0, 0.94, 0.74) if opened else Color(0.92, 0.88, 0.76))
				if not opened:
					_draw_cost_pips(lx, gy - 104.0, int(lm["coins"]), int(lm["cost"]))
			"spring":
				# 약수터 · 산삼
				draw_rect(Rect2(lx - 34.0, gy - 12.0, 68.0, 12.0), Color(0.38, 0.40, 0.40))
				draw_rect(Rect2(lx - 26.0, gy - 26.0, 22.0, 16.0), Color(0.46, 0.46, 0.44))
				draw_rect(Rect2(lx + 4.0, gy - 40.0, 18.0, 28.0), Color(0.42, 0.42, 0.40))
				draw_rect(Rect2(lx - 20.0, gy - 10.0, 26.0, 4.0), Color(0.30, 0.62, 0.72))
				draw_rect(Rect2(lx - 8.0, gy - 44.0, 3.0, 10.0), Color(0.30, 0.66, 0.30))
				draw_rect(Rect2(lx - 12.0, gy - 46.0, 5.0, 4.0), Color(0.34, 0.74, 0.34))
				draw_rect(Rect2(lx - 4.0, gy - 46.0, 5.0, 4.0), Color(0.34, 0.74, 0.34))
				draw_circle(Vector2(lx - 10.0, gy - 50.0), 3.0, Color(0.92, 0.30, 0.26))
				if opened:
					draw_circle(Vector2(lx, gy - 30.0), 30.0, Color(0.50, 0.96, 0.70, 0.14 + 0.03 * sin(anim_time * 4.0)))
				_draw_nameplate(lx, gy - 62.0, str(lm["label"]) + ("(완료)" if opened else "(%d)" % int(lm["cost"])), Color(0.78, 1.0, 0.86) if opened else Color(0.80, 0.96, 0.82))
				if not opened:
					_draw_cost_pips(lx, gy - 92.0, int(lm["coins"]), int(lm["cost"]))
			"beacon":
				# 봉화대
				draw_rect(Rect2(lx - 30.0, gy - 12.0, 60.0, 12.0), Color(0.44, 0.42, 0.40))
				draw_rect(Rect2(lx - 20.0, gy - 66.0, 40.0, 54.0), Color(0.52, 0.50, 0.48))
				draw_rect(Rect2(lx - 20.0, gy - 66.0, 12.0, 54.0), Color(0.42, 0.40, 0.38))
				draw_rect(Rect2(lx - 26.0, gy - 76.0, 52.0, 10.0), Color(0.36, 0.34, 0.32))
				draw_rect(Rect2(lx - 14.0, gy - 88.0, 28.0, 12.0), Color(0.30, 0.28, 0.26))
				if opened:
					var bf := sin(anim_time * 10.0) * 3.0
					var bglow := 0.18 + 0.05 * sin(anim_time * 7.0)
					draw_circle(Vector2(lx, gy - 100.0), 90.0 + bf, Color(1.0, 0.56, 0.20, bglow * 0.5))
					draw_circle(Vector2(lx, gy - 100.0), 54.0 + bf * 0.5, Color(1.0, 0.62, 0.24, bglow))
					draw_colored_polygon(PackedVector2Array([Vector2(lx - 12.0, gy - 88.0), Vector2(lx, gy - 116.0 - bf), Vector2(lx + 12.0, gy - 88.0)]), Color(0.96, 0.48, 0.14))
					draw_colored_polygon(PackedVector2Array([Vector2(lx - 5.0, gy - 88.0), Vector2(lx, gy - 104.0 - bf * 0.5), Vector2(lx + 5.0, gy - 88.0)]), Color(1.0, 0.90, 0.36))
				_draw_nameplate(lx, gy - 124.0, str(lm["label"]) + ("(점등)" if opened else "(%d)" % int(lm["cost"])), Color(1.0, 0.86, 0.56) if opened else Color(0.94, 0.88, 0.74))
				if not opened:
					_draw_cost_pips(lx, gy - 154.0, int(lm["coins"]), int(lm["cost"]))
			"lighthouse":
				# 뱃길 등대 (물가 돌탑)
				draw_rect(Rect2(lx - 26.0, gy - 14.0, 52.0, 26.0), Color(0.46, 0.44, 0.42))
				draw_rect(Rect2(lx - 12.0, gy - 84.0, 24.0, 72.0), Color(0.86, 0.84, 0.80))
				draw_rect(Rect2(lx - 12.0, gy - 66.0, 24.0, 12.0), Color(0.70, 0.24, 0.22))
				draw_rect(Rect2(lx - 12.0, gy - 42.0, 24.0, 12.0), Color(0.70, 0.24, 0.22))
				draw_rect(Rect2(lx - 16.0, gy - 96.0, 32.0, 12.0), Color(0.26, 0.26, 0.30))
				draw_rect(Rect2(lx - 10.0, gy - 104.0, 20.0, 8.0), Color(0.24, 0.24, 0.28))
				if opened:
					var lcol := Color(1.0, 0.90, 0.50)
					draw_circle(Vector2(lx, gy - 90.0), 40.0, Color(1.0, 0.86, 0.44, 0.20 + 0.05 * sin(anim_time * 5.0)))
					draw_rect(Rect2(lx - 7.0, gy - 92.0, 14.0, 8.0), lcol)
					if phase == Phase.NIGHT or phase == Phase.DUSK_WARNING:
						var beam_a := 0.16
						var bx_dir := -1.0 if sin(anim_time * 0.7) >= 0.0 else 1.0
						draw_colored_polygon(PackedVector2Array([Vector2(lx + bx_dir * 4.0, gy - 90.0), Vector2(lx + bx_dir * 230.0, gy - 130.0), Vector2(lx + bx_dir * 230.0, gy - 60.0)]), Color(1.0, 0.90, 0.56, beam_a))
				_draw_nameplate(lx, gy - 112.0, str(lm["label"]) + ("(점등)" if opened else "(%d)" % int(lm["cost"])), Color(1.0, 0.92, 0.68) if opened else Color(0.92, 0.88, 0.76))
				if not opened:
					_draw_cost_pips(lx, gy - 142.0, int(lm["coins"]), int(lm["cost"]))
			"treasure":
				# 숨겨진 보물 상자
				draw_rect(Rect2(lx - 30.0, gy - 8.0, 60.0, 8.0), Color(0.34, 0.26, 0.16))
				draw_rect(Rect2(lx - 26.0, gy - 36.0, 52.0, 28.0), Color(0.52, 0.32, 0.16))
				draw_rect(Rect2(lx - 26.0, gy - 36.0, 8.0, 28.0), Color(0.42, 0.25, 0.12))
				draw_rect(Rect2(lx - 28.0, gy - 42.0, 56.0, 10.0), Color(0.40, 0.24, 0.12))
				draw_rect(Rect2(lx - 28.0, gy - 22.0, 56.0, 4.0), Color(0.86, 0.68, 0.24))
				draw_rect(Rect2(lx - 5.0, gy - 26.0, 10.0, 10.0), Color(0.98, 0.84, 0.30))
				if opened:
					draw_circle(Vector2(lx, gy - 44.0), 44.0, Color(1.0, 0.86, 0.40, 0.14 + 0.03 * sin(anim_time * 5.0)))
					draw_rect(Rect2(lx - 28.0, gy - 58.0, 56.0, 8.0), Color(0.40, 0.24, 0.12))
				else:
					draw_circle(Vector2(lx + 24.0, gy - 48.0 + sin(anim_time * 2.6) * 4.0), 3.5, Color(1.0, 0.92, 0.56))
				_draw_nameplate(lx, gy - 68.0, str(lm["label"]) + ("(완료)" if opened else "(%d)" % int(lm["cost"])), Color(1.0, 0.92, 0.60) if opened else Color(0.94, 0.88, 0.72))
				if not opened:
					_draw_cost_pips(lx, gy - 98.0, int(lm["coins"]), int(lm["cost"]))


func _draw_mount_appearances() -> void:
	# Sprint 19: 영수 등장 이벤트 연출 — 해태는 땅이 갈라지며 솟아오르고(emerge), 청룡은 하늘에서 내려온다(descend)
	for ms in _mount_sites_runtime:
		if not bool(ms.get("appearing", false)):
			continue
		var mid := str(ms["id"])
		var mx := float(ms["x"])
		if not _is_in_draw_view(mx, 420.0):
			continue
		var dur := maxf(0.5, float(ms.get("appear_sec", 3.0)))
		var p := clampf(float(ms.get("appear_t", 0.0)) / dur, 0.0, 1.0)
		var gy := ground_y
		var style := str(ms.get("appear_style", "emerge"))
		var banner_txt := str(ms.get("appear_banner", "영수 강림!"))
		# 화면 섬광 (강림 중반에 가장 밝게)
		var flash_a := 0.26 * (1.0 - absf(p - 0.55) * 2.0)
		if flash_a > 0.01:
			draw_rect(Rect2(mx - 320.0, gy - 360.0, 640.0, 360.0), Color(0.82, 0.96, 1.0, flash_a))
		if style == "descend":
			# 1) 하늘 구름 소용돌이
			var sw := sin(anim_time * 3.0) * 14.0
			for ci in range(7):
				var cxp := mx + float(ci - 3) * 36.0 + sw * (1.0 if ci % 2 == 0 else -1.0) * 0.4
				var cyp := gy - 300.0 - float((ci * 7) % 26) + sin(anim_time * 2.2 + float(ci)) * 6.0
				draw_circle(Vector2(cxp, cyp), 32.0 - float(ci % 3) * 5.0, Color(0.14, 0.18, 0.32, 0.86))
				draw_circle(Vector2(cxp + 12.0, cyp - 9.0), 23.0, Color(0.24, 0.30, 0.48, 0.82))
			# 2) 빛기둥 (구름 → 연못)
			var beam_a := 0.16 + 0.10 * sin(anim_time * 9.0) + p * 0.20
			draw_colored_polygon(PackedVector2Array([
				Vector2(mx - 24.0, gy - 316.0), Vector2(mx + 24.0, gy - 316.0),
				Vector2(mx + 58.0, gy), Vector2(mx - 58.0, gy),
			]), Color(0.66, 0.90, 1.0, clampf(beam_a, 0.0, 0.62)))
			# 3) 번개 지그재그
			if p >= 0.20 and p < 0.92:
				var bolt_vis := 0.55 + 0.45 * sin(anim_time * 30.0)
				var bx := mx + 46.0 * (1.0 if int(anim_time * 6.0) % 2 == 0 else -1.0)
				var pts := PackedVector2Array([Vector2(bx, gy - 306.0), Vector2(bx - 16.0, gy - 232.0), Vector2(bx + 10.0, gy - 220.0), Vector2(bx - 12.0, gy - 150.0), Vector2(bx + 8.0, gy - 118.0)])
				for bi in range(pts.size() - 1):
					draw_line(pts[bi], pts[bi + 1], Color(0.86, 0.96, 1.0, 0.78 * bolt_vis), 3.0)
			# 4) 청룡 하강 (p 0.20~0.88 동안 gy-300 → gy, ease-in)
			var land_p := clampf((p - 0.18) / 0.70, 0.0, 1.0)
			var y_off := -300.0 * (1.0 - land_p * land_p)
			if p >= 0.16:
				draw_circle(Vector2(mx, gy + y_off - 30.0), 72.0, Color(0.40, 0.86, 1.0, 0.16))
				_draw_mount_sprite(mid, mx, gy + y_off, 1.0, true, anim_time * 9.0)
				for ti in range(5):
					var ty := gy + y_off + 10.0 + float(ti) * 26.0 - fmod(anim_time * 160.0, 26.0)
					if ty < gy:
						draw_circle(Vector2(mx + sin(anim_time * 11.0 + float(ti)) * 16.0, ty), 5.0 - float(ti) * 0.6, Color(0.60, 0.92, 1.0, 0.36))
			# 5) 착지 충격파
			if p >= 0.88:
				var lp := clampf((p - 0.88) / 0.12, 0.0, 1.0)
				draw_circle(Vector2(mx, gy - 16.0), 46.0 + lp * 90.0, Color(0.82, 0.96, 1.0, 0.34 * (1.0 - lp)))
				draw_arc(Vector2(mx, gy - 10.0), 30.0 + lp * 120.0, 0.0, TAU, 26, Color(0.72, 0.96, 1.0, 1.0 - lp), 5.0)
		else:
			# 해태: 지면 균열 → 땅에서 솟아오름
			var crack_p := clampf(p / 0.35, 0.0, 1.0)
			var split := 10.0 + crack_p * 52.0
			draw_circle(Vector2(mx, gy), split * 1.6, Color(0.36, 0.94, 0.86, 0.16 + 0.08 * sin(anim_time * 10.0)))
			draw_colored_polygon(PackedVector2Array([
				Vector2(mx - split, gy + 2.0), Vector2(mx - split * 0.5, gy - 7.0), Vector2(mx + split * 0.4, gy - 6.0),
				Vector2(mx + split, gy + 2.0), Vector2(mx + split * 0.4, gy + 14.0), Vector2(mx - split * 0.5, gy + 14.0),
			]), Color(0.06, 0.05, 0.05, 0.94))
			for ci2 in range(5):
				var cx2 := mx + float(ci2 - 2) * split * 0.5
				var dir2 := -1.0 if ci2 < 2 else 1.0
				draw_line(Vector2(cx2, gy), Vector2(cx2 + dir2 * (18.0 + crack_p * 26.0), gy + 12.0), Color(0.04, 0.04, 0.04, 0.88), 3.0)
			# 균열에서 새어 나오는 옥빛
			for gi in range(4):
				var gx := mx + float(gi - 1) * split * 0.55
				draw_line(Vector2(gx, gy + 1.0), Vector2(gx, gy - 10.0 - crack_p * 26.0 - sin(anim_time * 12.0 + float(gi)) * 6.0), Color(0.44, 0.98, 0.82, 0.70 * crack_p), 2.5)
			# 해태 솟아오름 (p 0.22~0.90 동안 gy+88 → gy, smoothstep)
			var rise_p := clampf((p - 0.18) / 0.70, 0.0, 1.0)
			var smooth := rise_p * rise_p * (3.0 - 2.0 * rise_p)
			var rise_off := 88.0 * (1.0 - smooth)
			if p >= 0.16:
				draw_circle(Vector2(mx, gy + rise_off - 34.0), 68.0, Color(0.36, 0.94, 0.84, 0.18))
				_draw_mount_sprite(mid, mx, gy + rise_off, 1.0, false, anim_time * 8.0)
				# 땅 아래 부분은 흙 단면으로 가려 '땅에서 솟는' 모습
				if rise_off > 1.0:
					draw_rect(Rect2(mx - 110.0, gy, 220.0, 96.0), Color(0.30, 0.23, 0.16, 1.0))
					draw_rect(Rect2(mx - 110.0, gy, 220.0, 4.0), Color(0.34, 0.48, 0.28, 1.0))
			# 솟아오른 뒤 충격파
			if p >= 0.88:
				var lp2 := clampf((p - 0.88) / 0.12, 0.0, 1.0)
				draw_arc(Vector2(mx, gy - 10.0), 30.0 + lp2 * 110.0, 0.0, TAU, 24, Color(0.60, 1.0, 0.86, 1.0 - lp2), 5.0)
		# 강림 배너 — 놓치지 않게 크게
		draw_rect(Rect2(mx - 215.0, gy - 244.0, 430.0, 46.0), Color(0.04, 0.06, 0.10, 0.84))
		draw_rect(Rect2(mx - 215.0, gy - 244.0, 430.0, 3.0), Color(0.62, 0.96, 1.0, 0.85))
		draw_string(KOREAN_FONT, Vector2(mx - 205.0, gy - 213.0), banner_txt, HORIZONTAL_ALIGNMENT_CENTER, 410, 15, Color(0.90, 1.0, 0.96))
		_draw_nameplate(mx, gy - 258.0, "영수 강림 이벤트 %d%%" % int(p * 100.0), Color(1.0, 0.94, 0.66))


func _draw_mount_sites() -> void:
	# Sprint 23: 섬별 탈것 지대 (황소 우리 · 노루 샘터 · 호랑이 바위굴 · 해태 석상 제단)
	var gy := ground_y
	for ms in _mount_sites_runtime:
		var mx := float(ms["x"])
		if not _is_in_draw_view(mx, 240.0):
			continue
		var mid := str(ms["id"])
		var disc := _is_mount_discovered(mid)
		var unl := _is_mount_unlocked(mid)
		var appearing := bool(ms.get("appearing", false))
		var paid_j := int(ms.get("paid_jades", 0))
		var cost_j := int(ms.get("cost", 0))
		var glow := Color(0.72, 1.0, 0.94) if unl else Color(0.84, 0.94, 0.92)
		if not disc:
			# Sprint 30 (34번): 서식지로 이어지는 접근 이정표 돌탑 3기 — 화살표가 서식지 방향을 가리킨다
			var inward := -1.0 if float(ms.get("x", 0.0)) < 0.0 else 1.0
			var ws_arr := get_mount_waystones(mid)
			for k3 in range(ws_arr.size()):
				var sx3 := float(ws_arr[k3])
				if not _is_in_draw_view(sx3, 60.0):
					continue
				draw_rect(Rect2(sx3 - 15.0, gy - 10.0, 30.0, 10.0), Color(0.44, 0.42, 0.38))
				draw_rect(Rect2(sx3 - 11.0, gy - 20.0, 22.0, 10.0), Color(0.54, 0.52, 0.46))
				draw_rect(Rect2(sx3 - 6.0, gy - 28.0, 12.0, 8.0), Color(0.62, 0.60, 0.54))
				var ax3 := sx3 + inward * 2.0
				draw_colored_polygon(PackedVector2Array([Vector2(ax3, gy - 44.0), Vector2(ax3 + inward * 14.0, gy - 38.0), Vector2(ax3, gy - 32.0)]), Color(0.96, 0.84, 0.40, 0.9))
				if k3 == ws_arr.size() - 1:
					_draw_nameplate(sx3, gy - 56.0, "%s 서식지 %s %dpx" % [str(ms.get("waystone_label", _mount_label(mid))), "→" if inward > 0.0 else "←", int(absf(float(ms["x"]) - sx3))], Color(0.92, 0.98, 0.88))
		if mid == "haetae":
			draw_rect(Rect2(mx - 44.0, gy - 12.0, 88.0, 12.0), Color(0.42, 0.42, 0.44))
			draw_rect(Rect2(mx - 32.0, gy - 26.0, 64.0, 14.0), Color(0.50, 0.50, 0.52))
			draw_rect(Rect2(mx - 24.0, gy - 54.0, 48.0, 28.0), Color(0.26, 0.52, 0.52) if unl else Color(0.34, 0.46, 0.46))
			draw_rect(Rect2(mx - 26.0, gy - 62.0, 20.0, 18.0), Color(0.30, 0.58, 0.58) if unl else Color(0.38, 0.50, 0.50))
			draw_rect(Rect2(mx - 22.0, gy - 72.0, 5.0, 12.0), Color(0.96, 0.84, 0.36))
			draw_rect(Rect2(mx - 12.0, gy - 58.0, 4.0, 4.0), Color(1.0, 0.92, 0.44) if unl else Color(0.70, 0.74, 0.70))
			draw_circle(Vector2(mx + 6.0, gy - 44.0), 5.0, Color(0.92, 0.76, 0.30))
			draw_rect(Rect2(mx + 8.0, gy - 40.0, 3.0, 8.0), Color(0.86, 0.30, 0.24))
			if unl:
				draw_circle(Vector2(mx, gy - 52.0), 54.0, Color(0.36, 0.90, 0.84, 0.12 + 0.04 * sin(anim_time * 5.0)))
			elif disc and not appearing:
				draw_circle(Vector2(mx + 20.0, gy - 66.0 + sin(anim_time * 2.4) * 4.0), 3.5, Color(0.70, 1.0, 0.78))
		elif mid == "bull":
			# 황소 우리: 나무 울타리 + 소뿔 깃발
			for fi in range(6):
				draw_rect(Rect2(mx - 54.0 + float(fi) * 20.0, gy - 22.0, 4.0, 22.0), Color(0.46, 0.32, 0.18))
			draw_rect(Rect2(mx - 56.0, gy - 18.0, 116.0, 4.0), Color(0.52, 0.36, 0.20))
			draw_rect(Rect2(mx - 22.0, gy - 42.0, 44.0, 22.0), Color(0.44, 0.30, 0.20) if not unl else Color(0.62, 0.44, 0.26))
			draw_rect(Rect2(mx - 30.0, gy - 48.0, 12.0, 12.0), Color(0.36, 0.24, 0.16))
			draw_colored_polygon(PackedVector2Array([Vector2(mx - 30.0, gy - 46.0), Vector2(mx - 40.0, gy - 54.0), Vector2(mx - 28.0, gy - 40.0)]), Color(0.92, 0.88, 0.74))
			draw_rect(Rect2(mx + 12.0, gy - 60.0, 3.0, 26.0), Color(0.32, 0.22, 0.14))
			draw_colored_polygon(PackedVector2Array([Vector2(mx + 15.0, gy - 60.0), Vector2(mx + 34.0, gy - 54.0), Vector2(mx + 15.0, gy - 48.0)]), Color(0.90, 0.66, 0.24))
			if unl:
				draw_circle(Vector2(mx, gy - 34.0), 48.0, Color(0.92, 0.70, 0.30, 0.10 + 0.04 * sin(anim_time * 5.0)))
			elif disc and not appearing:
				draw_circle(Vector2(mx + 34.0, gy - 66.0 + sin(anim_time * 2.4) * 4.0), 3.5, Color(0.70, 1.0, 0.78))
		elif mid == "noru":
			# 노루 샘터: 둥근 샘 + 갈대
			draw_circle(Vector2(mx, gy - 2.0), 34.0, Color(0.24, 0.30, 0.26))
			draw_circle(Vector2(mx, gy - 2.0), 28.0, Color(0.16, 0.42, 0.48) if not is_winter() else Color(0.66, 0.80, 0.88))
			for ri in range(4):
				draw_rect(Rect2(mx - 30.0 + float(ri) * 16.0, gy - 34.0, 3.0, 30.0), Color(0.36, 0.52, 0.30))
			draw_rect(Rect2(mx + 16.0, gy - 56.0, 10.0, 30.0), Color(0.50, 0.34, 0.20) if unl else Color(0.42, 0.34, 0.28))
			draw_rect(Rect2(mx + 12.0, gy - 66.0, 18.0, 12.0), Color(0.56, 0.38, 0.22) if unl else Color(0.48, 0.40, 0.34))
			if unl:
				draw_circle(Vector2(mx + 14.0, gy - 44.0), 48.0, Color(0.42, 0.92, 0.86, 0.10 + 0.04 * sin(anim_time * 5.0)))
			elif disc and not appearing:
				draw_circle(Vector2(mx + 30.0, gy - 70.0 + sin(anim_time * 2.4) * 4.0), 3.5, Color(0.70, 1.0, 0.96))
		elif mid == "tiger":
			# 호랑이 바위굴
			draw_colored_polygon(PackedVector2Array([Vector2(mx - 54.0, gy), Vector2(mx - 34.0, gy - 42.0), Vector2(mx - 6.0, gy - 62.0), Vector2(mx + 26.0, gy - 50.0), Vector2(mx + 52.0, gy), Vector2(mx + 26.0, gy), Vector2(mx + 14.0, gy - 22.0), Vector2(mx - 18.0, gy - 22.0), Vector2(mx - 30.0, gy)]), Color(0.40, 0.36, 0.32) if not unl else Color(0.54, 0.44, 0.30))
			draw_colored_polygon(PackedVector2Array([Vector2(mx - 18.0, gy), Vector2(mx - 18.0, gy - 22.0), Vector2(mx + 14.0, gy - 22.0), Vector2(mx + 26.0, gy)]), Color(0.08, 0.07, 0.06))
			if unl:
				draw_circle(Vector2(mx, gy - 30.0), 56.0, Color(0.96, 0.72, 0.30, 0.10 + 0.04 * sin(anim_time * 5.0)))
			elif disc and not appearing:
				draw_circle(Vector2(mx + 2.0, gy - 30.0 + sin(anim_time * 2.4) * 4.0), 4.0, Color(1.0, 0.90, 0.40))
		if not disc:
			# Sprint 30 (34번): 발견 전 서식지 위로 신비로운 기운(떠오르는 빛 입자)
			for wi2 in range(3):
				var wt := fmod(anim_time * 0.4 + float(wi2) * 0.33, 1.0)
				var wx2 := mx + sin(anim_time * 1.7 + float(wi2) * 2.1) * 14.0 + float(wi2 - 1) * 9.0
				draw_circle(Vector2(wx2, gy - 66.0 - wt * 26.0), 3.0, Color(0.92, 1.0, 0.86, (1.0 - wt) * 0.55))
		var h_lbl := str(ms["label"])
		if unl:
			h_lbl += " — %s(탑승)" % _mount_label(mid)
		elif appearing:
			h_lbl += " — %s 등장 중!" % _mount_label(mid)
		elif disc:
			h_lbl += " (옥 %d/%d)" % [paid_j, cost_j]
		else:
			h_lbl += " (발견 전)"
		var name_y := gy - 82.0
		if mid == "haetae":
			name_y = gy - 82.0
		elif mid == "bull":
			name_y = gy - 84.0
		elif mid == "noru":
			name_y = gy - 88.0
		elif mid == "tiger":
			name_y = gy - 92.0
		_draw_nameplate(mx, name_y, h_lbl, glow)
		if disc and not unl and not appearing:
			_draw_jade_pips(mx, name_y - 30.0, paid_j, cost_j)
			var lock_s := get_mount_site_lock_reason(mid)
			if lock_s != "":
				_draw_nameplate(mx, name_y - 50.0, lock_s, Color(0.98, 0.68, 0.56))


func _draw_signposts() -> void:
	var gy := ground_y
	for sp in signposts:
		var sx := float(sp["x"])
		if not _is_in_draw_view(sx, 160.0):
			continue
		var is_right := sx > 0.0
		draw_rect(Rect2(sx - 2.0, gy - 46.0, 4.0, 46.0), Color(0.36, 0.26, 0.16))
		draw_rect(Rect2(sx - 26.0, gy - 62.0, 52.0, 18.0), Color(0.62, 0.46, 0.26))
		draw_rect(Rect2(sx - 26.0, gy - 62.0, 52.0, 3.0), Color(0.74, 0.56, 0.32))
		# 화살표 깃발
		draw_colored_polygon(PackedVector2Array([
			Vector2(sx + (-22.0 if is_right else 22.0), gy - 56.0),
			Vector2(sx + (-30.0 if is_right else 30.0), gy - 53.0),
			Vector2(sx + (-22.0 if is_right else 22.0), gy - 50.0),
		]), Color(0.94, 0.80, 0.42))
		draw_rect(Rect2(sx - 10.0, gy - 56.0, 20.0, 3.0), Color(0.30, 0.20, 0.12))
		_draw_nameplate(sx, gy - 68.0, "이정표 (본진 귀환)", Color(1.0, 0.90, 0.66))


func _draw_shipyard() -> void:
	if shipyard.is_empty():
		return
	var sx := float(shipyard["x"])
	var gy := ground_y
	var stages: Array = shipyard.get("stages", [])
	var st := int(shipyard.get("stage", 0))
	# 포구 부두 · 조선소 건물
	draw_rect(Rect2(sx - 78.0, gy - 10.0, 156.0, 10.0), Color(0.40, 0.30, 0.20))
	draw_rect(Rect2(sx - 70.0, gy - 12.0, 140.0, 4.0), Color(0.52, 0.40, 0.26))
	for px in [-66.0, 60.0]:
		draw_rect(Rect2(sx + px, gy - 12.0, 6.0, 12.0), Color(0.32, 0.24, 0.16))
	# 목조 작업장
	draw_rect(Rect2(sx - 66.0, gy - 58.0, 54.0, 46.0), Color(0.52, 0.40, 0.28))
	draw_rect(Rect2(sx - 66.0, gy - 58.0, 12.0, 46.0), Color(0.42, 0.32, 0.22))
	draw_rect(Rect2(sx - 72.0, gy - 68.0, 66.0, 10.0), Color(0.20, 0.24, 0.32))
	draw_rect(Rect2(sx - 62.0, gy - 76.0, 46.0, 8.0), Color(0.24, 0.28, 0.38))
	draw_rect(Rect2(sx - 60.0, gy - 46.0, 16.0, 16.0), Color(0.18, 0.14, 0.12))
	# 재목 더미 & 기중 틀
	for b in range(3):
		draw_rect(Rect2(sx - 64.0, gy - 4.0 - float(b) * 4.0, 34.0, 4.0), Color(0.58, 0.42, 0.24))
	draw_rect(Rect2(sx + 54.0, gy - 92.0, 4.0, 82.0), Color(0.38, 0.28, 0.18))
	draw_rect(Rect2(sx + 30.0, gy - 92.0, 28.0, 4.0), Color(0.38, 0.28, 0.18))
	draw_line(Vector2(sx + 32.0, gy - 88.0), Vector2(sx + 32.0, gy - 60.0), Color(0.72, 0.62, 0.44), 2.0)
	# 간판
	draw_rect(Rect2(sx - 34.0, gy - 104.0, 68.0, 18.0), Color(0.30, 0.22, 0.14))
	draw_string(KOREAN_FONT, Vector2(sx - 28.0, gy - 90.0), "조선소", HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1.0, 0.88, 0.60))
	var ship_name := str(shipyard.get("ship_name", "판옥선"))
	if st >= stages.size():
		_draw_nameplate(sx, gy - 120.0, "%s 수리 완료 (%d/%d)" % [ship_name, st, stages.size()], Color(0.70, 1.0, 0.80))
	else:
		var stg: Dictionary = stages[st]
		_draw_nameplate(sx, gy - 120.0, "%s %d/%d단계: %s(%d/%d)" % [ship_name, st + 1, stages.size(), str(stg.get("label", "수리")), int(shipyard.get("coins", 0)), int(stg.get("cost", 4))], Color(1.0, 0.90, 0.64))
		_draw_cost_pips(sx, gy - 150.0, int(shipyard.get("coins", 0)), int(stg.get("cost", 4)))
	# 부두 쪽 물가 표식
	_draw_nameplate(sx + 40.0, gy - 34.0, "포구", Color(0.80, 0.92, 1.0))
	# 수리 중인 배 (stage 0..2) — 육상 드라이독
	if st < stages.size():
		_draw_panokseon(sx + 14.0, gy - 4.0, st, 0.0, false)


func _draw_panokseon(x: float, base_y: float, stage: int, bob: float, sailing: bool) -> void:
	if stage <= 0:
		# 낡아 부서진 선체 골격
		draw_rect(Rect2(x - 46.0, base_y - 14.0, 92.0, 6.0), Color(0.30, 0.22, 0.14))
		for i in range(5):
			var rx := x - 36.0 + float(i) * 18.0
			draw_colored_polygon(PackedVector2Array([Vector2(rx - 3.0, base_y - 12.0), Vector2(rx, base_y - 40.0 + float(i % 2) * 6.0), Vector2(rx + 3.0, base_y - 12.0)]), Color(0.34, 0.26, 0.16))
		draw_rect(Rect2(x - 20.0, base_y - 30.0, 40.0, 3.0), Color(0.28, 0.20, 0.12))
		draw_rect(Rect2(x + 24.0, base_y - 20.0, 18.0, 4.0), Color(0.28, 0.20, 0.12))
		return
	var hull_col := Color(0.44, 0.30, 0.16)
	var dark := Color(0.28, 0.19, 0.11)
	var sail_col := Color(0.92, 0.88, 0.76) if stage >= 2 else Color(0.64, 0.58, 0.48)
	var y := base_y + bob
	# 선체
	draw_colored_polygon(PackedVector2Array([
		Vector2(x - 52.0, y - 16.0), Vector2(x + 52.0, y - 16.0), Vector2(x + 40.0, y + 4.0), Vector2(x - 40.0, y + 4.0),
	]), hull_col)
	draw_rect(Rect2(x - 54.0, y - 18.0, 108.0, 4.0), Color(0.58, 0.42, 0.24))
	draw_rect(Rect2(x - 46.0, y - 13.0, 92.0, 3.0), dark)
	draw_rect(Rect2(x - 30.0, y - 8.0, 60.0, 3.0), dark)
	# 판옥 구조 (갑판 위 판자집)
	if stage >= 2:
		draw_rect(Rect2(x - 26.0, y - 32.0, 52.0, 16.0), Color(0.50, 0.34, 0.18))
		draw_rect(Rect2(x - 28.0, y - 35.0, 56.0, 4.0), Color(0.26, 0.28, 0.32))
		for wx in [-18.0, -4.0, 10.0]:
			draw_rect(Rect2(x + wx, y - 29.0, 8.0, 5.0), Color(0.86, 0.74, 0.48) if stage >= 3 else Color(0.36, 0.30, 0.24))
	# 돛대 & 돛
	if stage >= 2:
		draw_rect(Rect2(x - 2.0, y - 86.0, 4.0, 70.0), Color(0.34, 0.24, 0.14))
		if stage >= 3:
			draw_colored_polygon(PackedVector2Array([Vector2(x + 2.0, y - 82.0), Vector2(x + 40.0, y - 70.0), Vector2(x + 38.0, y - 40.0), Vector2(x + 2.0, y - 36.0)]), sail_col)
			draw_rect(Rect2(x + 2.0, y - 60.0, 36.0, 2.0), Color(0.72, 0.34, 0.26))
			draw_colored_polygon(PackedVector2Array([Vector2(x - 4.0, y - 85.0), Vector2(x - 22.0, y - 79.0), Vector2(x - 4.0, y - 73.0)]), Color(0.80, 0.24, 0.22))
		else:
			draw_colored_polygon(PackedVector2Array([Vector2(x + 2.0, y - 78.0), Vector2(x + 26.0, y - 66.0), Vector2(x + 22.0, y - 48.0), Vector2(x + 2.0, y - 40.0)]), sail_col)
			draw_rect(Rect2(x + 10.0, y - 62.0, 10.0, 5.0), Color(0.32, 0.26, 0.20))
	# 노 & 거북선 머리 (stage 3 완성)
	if stage >= 3:
		for o in range(3):
			var ox := x - 26.0 + float(o) * 24.0
			draw_line(Vector2(ox, y - 12.0), Vector2(ox - 14.0, y + 12.0), Color(0.52, 0.40, 0.24), 2.5)
		draw_rect(Rect2(x - 62.0, y - 20.0, 10.0, 8.0), Color(0.32, 0.56, 0.52))
		draw_rect(Rect2(x - 66.0, y - 18.0, 6.0, 4.0), Color(0.96, 0.84, 0.36))
		draw_rect(Rect2(x - 58.0, y - 26.0, 4.0, 6.0), Color(0.96, 0.84, 0.36))
		draw_rect(Rect2(x - 44.0, y - 20.0, 74.0, 4.0), Color(0.30, 0.52, 0.50))
		for sh in range(5):
			draw_circle(Vector2(x - 36.0 + float(sh) * 16.0, y - 16.0), 4.0, Color(0.34, 0.58, 0.56))
	if sailing:
		# 항해 중 물보라
		draw_rect(Rect2(x - 58.0, y + 4.0, 36.0, 3.0), Color(0.86, 0.94, 0.96, 0.55))
		draw_rect(Rect2(x - 70.0, y + 1.0, 18.0, 2.0), Color(0.86, 0.94, 0.96, 0.40))


func _draw_torches() -> void:
	if not are_torches_lit():
		return
	var torches := get_torches()
	for i in range(torches.size()):
		var tr: Dictionary = torches[i]
		var tx := float(tr["x"])
		if tx < _view_l_f - 120.0 or tx > _view_r_f + 120.0:
			continue
		var ty := float(tr["y"])
		var kind := str(tr["kind"])
		var sz := float(tr.get("size", 1.0))
		var lvl := get_torch_light_level(i)
		var fl := sin(anim_time * 11.0 + float(i) * 2.1) * 2.5 * lvl
		var hal_col := Color(1.0, 0.62, 0.24)
		var core_col := Color(1.0, 0.90, 0.46)
		if kind == "purple":
			hal_col = Color(0.68, 0.34, 0.92)
			core_col = Color(0.90, 0.62, 1.0)
		elif kind == "jade":
			hal_col = Color(0.30, 0.82, 0.80)
			core_col = Color(0.72, 1.0, 0.96)
		# 따뜻한 주변 광원 (3겹 halo, flicker에 따라 밝기·크기 요동)
		var base_r := 62.0 * sz
		draw_circle(Vector2(tx, ty), base_r * (1.15 + 0.10 * lvl), Color(hal_col.r, hal_col.g, hal_col.b, 0.07 * lvl))
		draw_circle(Vector2(tx, ty), base_r * 0.72, Color(hal_col.r, hal_col.g, hal_col.b, 0.13 * lvl))
		draw_circle(Vector2(tx, ty), base_r * 0.40, Color(hal_col.r, hal_col.g, hal_col.b, 0.23 * lvl))
		# 지면 빛 웅덩이
		draw_rect(Rect2(tx - 36.0 * sz, ground_y - 4.0, 72.0 * sz, 5.0), Color(hal_col.r, hal_col.g, hal_col.b, 0.18 * lvl))
		if kind == "camp":
			continue
		# 횃대/화로
		draw_rect(Rect2(tx - 2.0, ty, 4.0, maxf(0.0, ground_y - ty)), Color(0.30, 0.22, 0.14))
		if kind == "purple" or kind == "jade":
			draw_rect(Rect2(tx - 6.0 * sz, ty - 5.0, 12.0 * sz, 6.0), Color(0.34, 0.30, 0.36))
		# 흔들리는 불꽃 (3겹)
		var fh := 13.0 * sz * (0.85 + 0.3 * lvl)
		draw_colored_polygon(PackedVector2Array([
			Vector2(tx - 5.5 * sz, ty), Vector2(tx - 2.0 * sz + fl * 0.4, ty - fh * 0.65),
			Vector2(tx + fl * 0.6, ty - fh), Vector2(tx + 3.0 * sz + fl * 0.3, ty - fh * 0.6), Vector2(tx + 5.5 * sz, ty),
		]), Color(hal_col.r, hal_col.g, hal_col.b, 0.95))
		draw_colored_polygon(PackedVector2Array([
			Vector2(tx - 2.5 * sz, ty), Vector2(tx + fl * 0.35, ty - fh * 0.62), Vector2(tx + 2.5 * sz, ty),
		]), Color(core_col.r, core_col.g, core_col.b, 0.98))
		for e in range(2):
			var et := fmod(anim_time * 1.3 + float(i) * 0.27 + float(e) * 0.5, 1.0)
			draw_rect(Rect2(tx - 3.0 + float(e) * 6.0 + sin(anim_time * 5.0 + float(i)) * 3.0, ty - fh - et * 26.0, 2.0, 2.0), Color(1.0, 0.72, 0.32, (1.0 - et) * 0.8))


func _draw_night_atmosphere() -> void:
	if phase != Phase.NIGHT and phase != Phase.DUSK_WARNING:
		return
	var cam_x: float = cam.position.x if cam != null else king_x
	var alpha := 0.22 if phase == Phase.NIGHT else 0.12
	for i in range(3):
		var mx := cam_x - 700.0 + fmod(float(i * 420) + water_time * (6.0 + float(i) * 2.0), 1400.0)
		draw_rect(Rect2(mx, ground_y - 34.0 - float(i) * 8.0, 260.0, 10.0), Color(0.72, 0.80, 0.94, alpha * 0.20))
	if phase == Phase.NIGHT:
		for i in range(18):
			var fx := cam_x - 600.0 + float((i * 211) % 1200)
			var fy := ground_y - 40.0 - float((i * 37) % 90) + sin(anim_time * 1.3 + float(i)) * 8.0
			var tw := 0.5 + 0.5 * sin(anim_time * 3.1 + float(i) * 1.7)
			if tw > 0.25:
				draw_circle(Vector2(fx, fy), 2.0, Color(0.90, 1.0, 0.56, 0.45 * tw))


func _draw_water_base(sky_top: Color, sky_bot: Color, winter: bool) -> void:
	if _bg_v2_on():
		var cam_v2: float = cam.position.x if cam != null else king_x
		var half_v2 := get_visible_world_half_width(60.0)
		_draw_bg_v2_water(cam_v2, cam_v2 - half_v2, cam_v2 + half_v2)
		return
	var cam_x: float = cam.position.x if cam != null else king_x
	var view_l := cam_x - 780.0
	var view_w := 1560.0
	var wy := water_y
	if wy >= 720.0:
		return
	var depth := 740.0 - wy
	var deep := Color(0.06, 0.16, 0.24)
	var mid := Color(0.08, 0.26, 0.34)
	var shallow := Color(0.12, 0.38, 0.44)
	if phase == Phase.DUSK_WARNING:
		deep = Color(0.14, 0.12, 0.26)
		mid = Color(0.24, 0.18, 0.32)
		shallow = Color(0.46, 0.30, 0.34)
	elif phase == Phase.NIGHT:
		deep = Color(0.03, 0.06, 0.14)
		mid = Color(0.05, 0.10, 0.20)
		shallow = Color(0.08, 0.16, 0.28)
	elif phase == Phase.DAWN_SUMMARY:
		deep = Color(0.12, 0.16, 0.28)
		mid = Color(0.22, 0.26, 0.38)
		shallow = Color(0.42, 0.38, 0.44)
	if winter:
		deep = deep.lerp(Color(0.20, 0.28, 0.36), 0.35)
		shallow = shallow.lerp(Color(0.60, 0.70, 0.78), 0.35)
	shallow = shallow.lerp(sky_bot.darkened(0.25), 0.22)
	var bands := 4
	for b in range(bands):
		var t0 := float(b) / float(bands)
		var col := shallow.lerp(mid, minf(1.0, t0 * 1.6)).lerp(deep, maxf(0.0, (t0 - 0.45) * 1.8))
		draw_rect(Rect2(view_l, wy + depth * t0, view_w, depth / float(bands) + 1.5), col)
	# 하늘 반사 (거울처럼 sky_bot 이 수면 위쪽에)
	draw_rect(Rect2(view_l, wy, view_w, depth * 0.45), Color(sky_bot.r, sky_bot.g, sky_bot.b, 0.22))
	draw_rect(Rect2(view_l, wy + depth * 0.45, view_w, depth * 0.55), Color(sky_top.r, sky_top.g, sky_top.b, 0.16))
	# 물가 돌/흙둑
	draw_rect(Rect2(view_l, wy - 6.0, view_w, 6.0), Color(0.14, 0.11, 0.08))
	# 찰랑이는 물가 포말
	var foam := 0.65 + 0.25 * sin(water_time * 2.2)
	draw_rect(Rect2(view_l, wy - 1.5, view_w, 3.0), Color(0.86, 0.94, 0.94, 0.35 * foam))
	# 흐르는 물결 하이라이트 (물이 왼쪽→오른쪽으로 흐름)
	var flow_speed := float(balance.get_value("water", "flow_speed", 46.0))
	var wave_count := int(balance.get_value("water", "wave_count", 40))
	var depth_i := int(maxf(24.0, depth - 12.0))
	for i in range(wave_count):
		var seed_x := float((i * 211) % 1520)
		var wx := view_l + fmod(seed_x + water_time * flow_speed * (0.6 + 0.4 * float(i % 3)), view_w)
		var wyy := wy + 7.0 + float((i * 53) % depth_i)
		var wlen := 18.0 + float((i * 17) % 34)
		var a := (0.10 + 0.10 * sin(water_time * 1.8 + float(i))) * (0.6 + 0.4 * float(i % 2))
		draw_rect(Rect2(wx, wyy, wlen, 2.0), Color(0.82, 0.94, 0.96, maxf(0.03, a)))
	# 하늘/달빛 기둥 반사
	var cel_x := cam_x + 230.0
	for k in range(10):
		var yy := wy + 6.0 + float(k) * (depth - 14.0) / 10.0
		var wob := sin(water_time * 2.4 + float(k) * 0.9) * (5.0 + float(k) * 1.6)
		var ww := 34.0 + float(k) * 7.0 + sin(water_time * 3.1 + float(k)) * 8.0
		var ccol := Color(1.0, 0.94, 0.72) if phase != Phase.NIGHT else Color(0.80, 0.86, 1.0)
		draw_rect(Rect2(cel_x - ww * 0.5 + wob, yy, ww, 3.0), Color(ccol.r, ccol.g, ccol.b, 0.14 + 0.04 * sin(water_time * 2.0 + float(k))))


func _draw_water_reflections() -> void:
	var cam_x: float = cam.position.x if cam != null else king_x
	var view_l := cam_x - 780.0
	var view_w := 1560.0
	var wy := water_y
	if wy >= 720.0:
		return
	var depth := 740.0 - wy
	var strength := float(balance.get_value("water", "reflection_strength", 0.30))
	var squash := float(balance.get_value("water", "reflection_squash", 0.45))
	# 주변(성벽·본진·세자·배·횃불·귀문 등)의 색감/실루엣이 거꾸로 비쳐 일렁임
	for s in get_water_reflection_sources():
		var sx := float(s["x"])
		if sx < view_l - 120.0 or sx > view_l + view_w + 120.0:
			continue
		var sh := float(s.get("height", 70.0))
		var sw := float(s.get("width", 46.0))
		var scol: Color = s["color"]
		var kind := str(s.get("kind", ""))
		var strips := 5
		for k in range(strips):
			var frac := float(k) / float(strips)
			var yy := wy + 6.0 + frac * sh * squash
			var wob := sin(water_time * 2.6 + yy * 0.11 + sx * 0.013) * (3.0 + frac * 5.0)
			var strip_w := sw * (1.0 - frac * 0.35)
			var alpha := strength * (0.85 - frac * 0.55)
			if kind == "torch":
				alpha = strength * (1.20 - frac * 0.5) * (0.75 + 0.25 * sin(water_time * 9.0 + sx))
			draw_rect(Rect2(sx - strip_w * 0.5 + wob, yy, strip_w, maxf(2.0, sh * squash / float(strips) * 0.9)), Color(scol.r, scol.g, scol.b, clampf(alpha, 0.0, 0.6)))
	# 비 / 파문 (동심원 물결)
	for r in water_ripples:
		var rr := get_ripple_radius(r)
		var t := clampf(float(r["age"]) / maxf(0.05, float(r["life"])), 0.0, 1.0)
		var ra := (1.0 - t) * 0.75 * maxf(0.35, rain_intensity)
		var rc := Vector2(float(r["x"]), wy + 18.0 + fmod(float(r["x"]) * 0.37, maxf(20.0, depth - 30.0)))
		draw_arc(rc, rr, 0.0, TAU, 22, Color(0.86, 0.96, 1.0, ra), 2.0)
		draw_arc(rc, rr * 0.55, 0.0, TAU, 18, Color(0.86, 0.96, 1.0, ra * 0.6), 1.5)
		draw_arc(rc, rr * 0.25, 0.0, TAU, 14, Color(0.86, 0.96, 1.0, ra * 0.35), 1.0)
	# 물가 은은한 물빛 경계
	draw_rect(Rect2(view_l, wy, view_w, 2.0), Color(0.86, 0.96, 0.96, 0.22))


func _draw_shipyard_ship() -> void:
	if shipyard.is_empty():
		return
	var stages: Array = shipyard.get("stages", [])
	var st := int(shipyard.get("stage", 0))
	if st >= stages.size() and sailing_anim_timer <= 0.0:
		var bob := sin(water_time * 1.6) * 2.0
		_draw_panokseon(float(shipyard["x"]) + 6.0, water_y + 14.0 + bob, 3, 0.0, false)


func _draw_sailing_anim() -> void:
	if sailing_anim_timer <= 0.0:
		return
	var cam_x: float = cam.position.x if cam != null else king_x
	var view_l := cam_x - 760.0
	var view_w := 1520.0
	var prog := 1.0 - clampf(sailing_anim_timer / 2.2, 0.0, 1.0)
	var sx := lerpf(view_l - 100.0, view_l + view_w + 100.0, prog)
	var bob := sin(water_time * 3.0) * 2.0
	_draw_panokseon(sx, water_y + 16.0 + bob, 3, 0.0, true)
	_draw_nameplate(sx, water_y - 96.0, "출항!", Color(1.0, 0.92, 0.62))


func _draw_bg_load_overlay(cam_x: float) -> void:
	# Sprint 34A: 섬 이동/자산 준비 중 검은 화면 대신 짧은 진행률 바 (화면 고정)
	if island_load_timer <= 0.0:
		return
	var scr := _bg_v2_screen_rect(cam_x)
	var prog := clampf(island_load_progress, 0.0, 1.0)
	draw_rect(scr, Color(0.03, 0.04, 0.07, 0.72))
	var bw := minf(520.0, scr.size.x * 0.62)
	var bh := 14.0
	var bx := scr.position.x + (scr.size.x - bw) * 0.5
	var by := scr.position.y + scr.size.y * 0.5 + 6.0
	draw_rect(Rect2(bx - 4.0, by - 4.0, bw + 8.0, bh + 8.0), Color(0.10, 0.12, 0.18, 0.92))
	draw_rect(Rect2(bx, by, bw * prog, bh), Color(1.0, 0.82, 0.42, 0.95))
	draw_rect(Rect2(bx, by, bw, bh), Color(0.96, 0.88, 0.66, 0.35), false, 1.5)
	var title := "섬 자산 불러오는 중… %d%%" % int(round(prog * 100.0))
	draw_string(KOREAN_FONT, Vector2(scr.position.x, by - 16.0), title, HORIZONTAL_ALIGNMENT_CENTER, scr.size.x, 20, Color(1.0, 0.94, 0.78))
	bg_load_overlay_draws += 1


func _draw_rain() -> void:
	if rain_intensity <= 0.01:
		return
	var cam_x: float = cam.position.x if cam != null else king_x
	var view_l := cam_x - 780.0
	var view_w := 1560.0
	var inten := rain_intensity
	# 비 구름에 덮인 어스름한 공기
	draw_rect(Rect2(view_l, -260.0, view_w, 1000.0), Color(0.14, 0.20, 0.28, 0.16 * inten))
	# 빗줄기
	var cnt := int(float(balance.get_value("weather", "rain_streak_count", 90)) * inten)
	var spd := float(balance.get_value("weather", "rain_speed", 800.0))
	for i in range(cnt):
		var seed_x := float((i * 173 + 53) % 1520) - 760.0
		var phase_off := float((i * 91) % 420)
		var y := fmod(phase_off + anim_time * spd * (0.8 + 0.2 * float(i % 3)), 980.0) - 200.0
		var x := cam_x + seed_x + y * 0.16
		var ln := 16.0 + float((i * 7) % 14)
		draw_line(Vector2(x, y), Vector2(x - ln * 0.16, y + ln), Color(0.78, 0.86, 0.96, 0.35 * inten), 1.5)
	# 지면 빗방울 튐
	for i in range(14):
		var gx := cam_x - 620.0 + fmod(float(i * 97 + 31) + anim_time * 40.0, 1240.0)
		var gt := fmod(anim_time * 3.0 + float(i) * 0.37, 1.0)
		if gt < 0.35:
			draw_arc(Vector2(gx, ground_y - 2.0), 3.0 + gt * 12.0, PI, TAU, 8, Color(0.82, 0.90, 0.98, (0.4 * inten) * (1.0 - gt / 0.35)), 1.5)


# =========================================================
# Sprint 14: 배경 디테일 · 분산 배치 · 변종 연출 · 픽셀 디자인 디테일
# =========================================================
func _draw_eve_crows(cam_x: float, night_mode: bool = false) -> void:
	var n := int(balance.get_value("blood_moon", "eve_crow_count", 7))
	if night_mode:
		n = maxi(4, n)
	for i in range(n):
		var ang_t := anim_time * (0.20 + 0.025 * float(i)) + float(i) * 1.37
		var cx := cam_x - 120.0 + sin(ang_t) * (320.0 + float((i * 53) % 140)) + float(i) * 26.0
		var cy := 104.0 + cos(ang_t * 1.3) * 48.0 + float((i * 37) % 64)
		var flap := sin(anim_time * 8.5 + float(i) * 1.1) * 5.5
		var col := Color(0.06, 0.05, 0.07, 0.86) if not night_mode else Color(0.04, 0.03, 0.04, 0.78)
		draw_line(Vector2(cx - 11.0, cy - flap), Vector2(cx, cy), col, 2.5)
		draw_line(Vector2(cx, cy), Vector2(cx + 11.0, cy - flap), col, 2.5)
		draw_rect(Rect2(cx - 2.0, cy - 1.0, 4.0, 3.0), col)
		var beak_dir := 1.0 if cos(ang_t) >= 0.0 else -1.0
		draw_rect(Rect2(cx + beak_dir * 3.0 - 1.0, cy, 2.0, 2.0), Color(0.30, 0.26, 0.20))


func _draw_midground_layer(cam_x: float, mtn_near: Color, season_idx: int, winter: bool) -> void:
	# 4층 중경: 나무·바위·초가·빈 들판이 월드 인덱스에 따라 변주된다 (타일 반복 방지)
	var f := 0.82
	var spacing := 210.0
	var off := fmod(cam_x * f, spacing)
	for i in range(-7, 8):
		var sx := cam_x + float(i) * spacing - off
		var idx := int(round((cam_x * f + float(i) * spacing - off) / spacing))
		var hsh := absi(idx * 7919 + 17) % 100
		var base: Color = mtn_near.darkened(0.10)
		if season_idx == 2:
			base = Color(0.28, 0.20, 0.14)
		elif winter:
			base = Color(0.34, 0.38, 0.42)
		if hsh < 22:
			var px := sx + float((hsh * 13) % 50) - 25.0
			var th := 112.0 + float(hsh % 5) * 9.0
			draw_rect(Rect2(px - 4.0, ground_y - 46.0, 8.0, 46.0), base.darkened(0.18))
			draw_colored_polygon(PackedVector2Array([Vector2(px - 34.0, ground_y - 34.0), Vector2(px, ground_y - th), Vector2(px + 34.0, ground_y - 34.0)]), base)
			draw_colored_polygon(PackedVector2Array([Vector2(px - 25.0, ground_y - 58.0), Vector2(px, ground_y - th - 16.0), Vector2(px + 25.0, ground_y - 58.0)]), base.lightened(0.07))
			if winter:
				draw_colored_polygon(PackedVector2Array([Vector2(px - 12.0, ground_y - th * 0.78), Vector2(px, ground_y - th), Vector2(px + 12.0, ground_y - th * 0.78)]), Color(0.94, 0.96, 0.98, 0.60))
		elif hsh < 42:
			var px2 := sx + float((hsh * 7) % 40) - 20.0
			var th2 := 74.0 + float(hsh % 4) * 10.0
			draw_rect(Rect2(px2 - 5.0, ground_y - 40.0, 10.0, 40.0), base.darkened(0.22))
			draw_circle(Vector2(px2, ground_y - th2), 30.0, base)
			draw_circle(Vector2(px2 - 20.0, ground_y - th2 + 12.0), 20.0, base.lightened(0.05))
			draw_circle(Vector2(px2 + 22.0, ground_y - th2 + 14.0), 18.0, base.darkened(0.06))
		elif hsh < 56:
			var px3 := sx + float((hsh * 11) % 60) - 30.0
			var rock := base.lerp(Color(0.34, 0.34, 0.36), 0.42)
			draw_rect(Rect2(px3 - 26.0, ground_y - 16.0, 52.0, 16.0), rock)
			draw_rect(Rect2(px3 - 14.0, ground_y - 24.0, 26.0, 10.0), rock.lightened(0.10))
			draw_rect(Rect2(px3 - 26.0, ground_y - 16.0, 52.0, 3.0), rock.lightened(0.16))
		elif hsh < 66:
			# Sprint 21: 배경 초가 — 상호작용 건물과 확실히 구분되는 원경 톤 (안개 혼합·저대비·작은 크기·불 켜진 창 없음)
			var bg_cfg: Dictionary = balance.data.get("background", {}) if balance.data.get("background", {}) is Dictionary else {}
			var h_scale := float(bg_cfg.get("house_scale", 0.80))
			var h_blend := float(bg_cfg.get("house_tint_blend", 0.58))
			var h_alpha := float(bg_cfg.get("house_alpha", 0.62))
			var haze: Color = mtn_near.lerp(Color(0.80, 0.86, 0.92), 0.35)
			var hbase: Color = base.lerp(haze, h_blend)
			hbase.a = h_alpha
			var px4 := sx + float((hsh * 5) % 40) - 20.0
			var bw4 := 52.0 * h_scale
			var bh4 := 34.0 * h_scale
			var rh4 := 24.0 * h_scale
			var by4 := ground_y - bh4 - 2.0
			draw_rect(Rect2(px4 - bw4 * 0.5, by4, bw4, bh4), hbase.darkened(0.05))
			draw_colored_polygon(PackedVector2Array([
				Vector2(px4 - bw4 * 0.74, by4),
				Vector2(px4, by4 - rh4),
				Vector2(px4 + bw4 * 0.74, by4),
			]), hbase)
			# 지붕 결 (아주 옅은 저대비 선)
			draw_rect(Rect2(px4 - bw4 * 0.50, by4 - rh4 * 0.45, bw4 * 1.0, 2.0), Color(haze.r, haze.g, haze.b, 0.18))
			# 창: 불 켜진 밝은 창 대신 어두운 구멍
			draw_rect(Rect2(px4 - bw4 * 0.28, by4 + bh4 * 0.30, bw4 * 0.20, bh4 * 0.34), Color(hbase.r * 0.42, hbase.g * 0.42, hbase.b * 0.42, h_alpha * 0.85))
			draw_rect(Rect2(px4 + bw4 * 0.08, by4 + bh4 * 0.30, bw4 * 0.20, bh4 * 0.34), Color(hbase.r * 0.42, hbase.g * 0.42, hbase.b * 0.42, h_alpha * 0.85))
			# 원경 안개 띠
			var fog_a4 := float(bg_cfg.get("house_fog_alpha", 0.30))
			draw_rect(Rect2(px4 - bw4 * 0.95, by4 - rh4 - 4.0, bw4 * 1.9, bh4 + rh4 + 8.0), Color(0.82, 0.88, 0.94, fog_a4 * 0.35))


func _draw_ground_details(view_l: float, view_w: float, cam_x: float, grass_col: Color, soil_col: Color, deep_col: Color, season_idx: int, winter: bool) -> void:
	# 지면 질감: 풀숲·꽃·돌·흙 점박이·오솔길 (타일 인덱스로 변주)
	var start_ti := int(floor(view_l / 64.0)) - 1
	var end_ti := int(ceil((view_l + view_w) / 64.0)) + 1
	for ti in range(start_ti, end_ti + 1):
		var hsh := absi(ti * 2654435 + season_idx * 977 + 31) % 100
		var wx := float(ti) * 64.0 + float((hsh * 7) % 23)
		var gy := ground_y
		# 풀숲 튜움: 높이·굵기 변주
		var th := 4.0 + float(hsh % 4)
		draw_rect(Rect2(wx - 1.0, gy - th, 2.0, th), grass_col.darkened(0.18))
		draw_rect(Rect2(wx + 4.0, gy - th + 1.0, 2.0, th - 1.0), grass_col.darkened(0.10))
		if hsh % 7 == 0:
			draw_rect(Rect2(wx + 9.0, gy - th + 2.0, 2.0, th - 2.0), grass_col.darkened(0.24))
		# 꽃 (봄·여름) / 낙엽 (가을) / 눈덩이 (겨울)
		if not winter and hsh % 9 == 1:
			var fc := Color(0.96, 0.76, 0.84) if season_idx == 0 else Color(0.98, 0.94, 0.72)
			if season_idx == 2:
				fc = Color(0.84, 0.50, 0.22)
			draw_rect(Rect2(wx + 16.0, gy - 5.0, 2.0, 2.0), fc)
			draw_rect(Rect2(wx + 18.0, gy - 6.0, 2.0, 2.0), fc.lightened(0.14))
			draw_rect(Rect2(wx + 17.0, gy - 3.0, 2.0, 2.0), Color(0.36, 0.52, 0.24))
		# 돌·흙 점박이 (변주)
		if hsh % 11 == 3:
			var stone := Color(0.48, 0.48, 0.50) if not winter else Color(0.78, 0.82, 0.86)
			draw_rect(Rect2(wx + 22.0, gy - 4.0, 8.0, 4.0), stone.darkened(0.16))
			draw_rect(Rect2(wx + 23.0, gy - 5.0, 6.0, 2.0), stone.lightened(0.12))
		if hsh % 13 == 5:
			draw_rect(Rect2(wx + 30.0, gy + 22.0, 5.0, 3.0), soil_col.lightened(0.10))
			draw_rect(Rect2(wx + 40.0, gy + 34.0, 4.0, 3.0), deep_col.lightened(0.12))
		if hsh % 17 == 7:
			draw_rect(Rect2(wx + 12.0, gy + 26.0, 7.0, 2.0), soil_col.darkened(0.08))
	# 본진 근처 오솔길 (밟힌 흙길 + 디딤돌)
	var tcx := float(town_center.get("x", 0.0))
	if tcx > view_l - 400.0 and tcx < view_l + view_w + 400.0:
		draw_rect(Rect2(tcx - 230.0, ground_y + 6.0, 460.0, 10.0), soil_col.lightened(0.06))
		for k in range(-5, 6):
			var stx := tcx + float(k) * 42.0
			draw_rect(Rect2(stx - 8.0, ground_y + 8.0, 16.0, 3.0), Color(0.56, 0.50, 0.42, 0.55))
	# 비 올 때 땅 웅덩이
	if rain_intensity > 0.05:
		for i in range(4):
			var px := cam_x - 520.0 + float((i * 347) % 1040)
			draw_rect(Rect2(px, ground_y + 14.0, 46.0, 4.0), Color(0.62, 0.78, 0.84, 0.16 * rain_intensity))
			draw_rect(Rect2(px + 12.0, ground_y + 17.0, 26.0, 2.0), Color(0.86, 0.94, 0.98, 0.20 * rain_intensity))


func get_visible_world_half_width(margin: float = 60.0) -> float:
	# Sprint 31 (37번): 실제 창(논리) 폭의 절반 + 여유. 헤드리스/미확정 시 기존 기준선 780px 유지
	#  stretch canvas_items + aspect expand: 16:9(1280x720)=640 · 20:9(1600x720)=800 · 4:3=640
	var vw := 1280.0
	if not is_headless_test and get_viewport() != null:
		vw = get_viewport_rect().size.x
	return maxf(780.0, vw * 0.5 + margin)


func get_visible_world_y_span(margin: float = 120.0) -> Vector2:
	# Sprint 31 (37번): 카메라(y=360) 기준 세로로 보이는 월드 y 범위 (위, 아래). 세로가 늘어나는 비율(4:3 등) 대응
	var vh := 720.0
	if not is_headless_test and get_viewport() != null:
		vh = get_viewport_rect().size.y
	var cy := 360.0
	return Vector2(cy - vh * 0.5 - margin, cy + vh * 0.5 + margin)


func get_intro_vertical_cover(span: Vector2) -> Vector2:
	# Sprint 31 (37번): 인트로 세로 커버 (위 y, 높이) — 4:3처럼 화면이 세로로 늘어나는 비율도 빈틈없이 덮는다
	var top := minf(-260.0, span.x)
	var bottom := maxf(740.0, span.y)
	return Vector2(top, bottom - top)


func get_intro_cover_span(base_cam: float, cam_x: float, half_override: float = -1.0) -> Vector2:
	# Sprint 31 (37번): 인트로 장면이 불투명하게 덮어야 할 가로 범위 (좌표 x, 폭).
	#  기준 카메라 화면(base_cam 주변 view)과 패닝된 장면(cam_x±780)을 모두 포함 + 여유 60px →
	#  어떤 패닝 위치·화면 비율에서도 좌우로 게임 배경이나 빈틈이 비치지 않는다.
	var half := half_override if half_override > 0.0 else get_visible_world_half_width(90.0)
	var left := minf(base_cam - half, cam_x - 780.0) - 60.0
	var right := maxf(base_cam + half, cam_x + 780.0) + 60.0
	return Vector2(left, right - left)


func _get_bg_profile() -> Dictionary:
	var bp: Variant = _get_region().get("bg_profile", {})
	return bp if bp is Dictionary else {}



# =========================================================
# Sprint 33 (디자인 v2 1단계): 배경 — 미리 구운 래스터 텍스처 패럴랙스 레이어
#  하늘(별·달·노을) / 먼 산 2겹 / 중경 소나무숲 / 상단 소나무 가지 프레이밍 /
#  지면 띠(흙길·이끼·풀·물가 돌담) / 전경 물(수련·반사) + 갈대
#  모든 층은 정적 텍스처 1장을 타일링만 한다(런타임 재렌더 없음).
# =========================================================
func _bg_v2_load_key(key: String) -> bool:
	if not BG_V2_FILES.has(key):
		return false
	var path: String = BG_V2_DIR + str(BG_V2_FILES[key])
	if ResourceLoader.exists(path):
		var res: Variant = load(path)
		if res is Texture2D:
			bg_v2_tex[key] = res
			return true
	return false


func _load_bg_v2_textures() -> void:
	# Sprint 34A: 시작 섬(1섬) 첫 화면에 필요한 코어 자산(13종)만 먼저 로드한다.
	#  밤 전용 sky·moon은 지연 키로 남겨두고 필요 시(request_bg_v2_texture) 읽는다.
	#  헤드리스 테스트는 기존 S33 검증(15종 로드)을 그대로 유지하려고 전부 즉시 로드한다.
	bg_v2_tex.clear()
	bg_v2_lazy_pending.clear()
	bg_v2_lazy_loads = 0
	bg_v2_lazy_hits = 0
	var core_ok := 0
	for key in BG_V2_CORE_KEYS:
		if _bg_v2_load_key(str(key)):
			core_ok += 1
	if is_headless_test:
		for key in BG_V2_LAZY_KEYS:
			if _bg_v2_load_key(str(key)):
				bg_v2_lazy_loads += 1
	else:
		for key in BG_V2_LAZY_KEYS:
			if not bg_v2_tex.has(str(key)):
				bg_v2_lazy_pending.append(str(key))
	bg_v2_loaded = core_ok == BG_V2_CORE_KEYS.size()


func _bg_v2_on() -> bool:
	return bg_v2_loaded


func request_bg_v2_texture(key: String) -> bool:
	# 지연 로딩 진입점 — 이미 캐시에 있으면 재로드 없이 캐시 히트(재방문 재다운로드 방지).
	if bg_v2_tex.has(key):
		bg_v2_lazy_hits += 1
		bg_v2_lazy_pending.erase(key)
		return true
	if _bg_v2_load_key(key):
		bg_v2_lazy_loads += 1
		bg_v2_lazy_pending.erase(key)
		return true
	return false


func _bg_v2_ensure_phase_assets() -> void:
	# 해질녘·밤(밤 하늘·달)이 필요해지는 순간에만 지연 로드 — 낮 시작 로딩에는 포함되지 않는다
	if _bg_v2_sky_key() == "sky":
		if not bg_v2_tex.has("sky"):
			request_bg_v2_texture("sky")
		if not bg_v2_tex.has("moon"):
			request_bg_v2_texture("moon")


func get_region_bg_assets(idx: int) -> Array:
	# 섬별 전용 배경 자산 목록(밸런스 regions[idx].bg_assets, 없으면 빈 목록) — 후속 섬 전용/변주 자산 확장 지점
	var regs: Variant = balance.data.get("regions", [])
	if not (regs is Array):
		return []
	var reg_arr: Array = regs
	if idx < 0 or idx >= reg_arr.size() or not (reg_arr[idx] is Dictionary):
		return []
	var arr: Variant = (reg_arr[idx] as Dictionary).get("bg_assets", [])
	if arr is Array:
		return arr
	return []


func prefetch_bg_v2_for_region(idx: int) -> int:
	# 섬 이동 시 호출 — 그 섬 전용 자산(현재 0개)을 요청하고, 이미 캐시에 있는 키는 재로드 없이 캐시 히트로 센다.
	var newly := 0
	for k in get_region_bg_assets(idx):
		if bg_v2_tex.has(str(k)):
			bg_v2_lazy_hits += 1
			continue
		if request_bg_v2_texture(str(k)):
			newly += 1
	if bool(bg_v2_region_loaded.get(idx, false)):
		for k in (bg_v2_region_cache.get(idx, []) as Array):
			if bg_v2_tex.has(str(k)):
				bg_v2_lazy_hits += 1
	else:
		var cached_keys: Array = []
		for k in get_region_bg_assets(idx):
			if bg_v2_tex.has(str(k)):
				cached_keys.append(str(k))
		bg_v2_region_cache[idx] = cached_keys
		bg_v2_region_loaded[idx] = true
	return newly


func get_bg_v2_load_progress() -> Dictionary:
	var core_loaded := 0
	for k in BG_V2_CORE_KEYS:
		if bg_v2_tex.has(str(k)):
			core_loaded += 1
	var lazy_loaded := 0
	for k in BG_V2_LAZY_KEYS:
		if bg_v2_tex.has(str(k)):
			lazy_loaded += 1
	var total := BG_V2_CORE_KEYS.size() + BG_V2_LAZY_KEYS.size()
	var loaded := core_loaded + lazy_loaded
	# 지금 시간대에 필요한 자산 기준 진행률 (낮에는 밤 전용 지연 자산을 기다리지 않는다)
	var needed := BG_V2_CORE_KEYS.size() + (BG_V2_LAZY_KEYS.size() if phase != Phase.DAY else 0)
	var needed_loaded := core_loaded + (lazy_loaded if phase != Phase.DAY else 0)
	return {
		"core_loaded": core_loaded, "core_total": BG_V2_CORE_KEYS.size(),
		"lazy_loaded": lazy_loaded, "lazy_total": BG_V2_LAZY_KEYS.size(),
		"loaded": loaded, "total": total,
		"percent": float(loaded) / float(maxi(1, total)),
		"needed_percent": float(needed_loaded) / float(maxi(1, needed)),
		"pending": bg_v2_lazy_pending.duplicate(),
		"loads": bg_v2_lazy_loads, "cache_hits": bg_v2_lazy_hits,
		"region_loaded": bg_v2_region_loaded.duplicate(),
	}


func start_island_load_progress(region_idx: int, new_assets: int = 0) -> void:
	# 섬 이동 로딩 표시 — 검은 화면 대신 짧은 진행률 바 (0.9~1.8초)
	island_load_last_region = region_idx
	island_load_progress = clampf(float(get_bg_v2_load_progress()["needed_percent"]), 0.0, 1.0)
	island_load_timer = clampf(0.9 + 0.25 * float(new_assets), 0.9, 1.8)


func _update_island_load(delta: float) -> void:
	if island_load_timer > 0.0:
		island_load_timer = maxf(0.0, island_load_timer - delta)
	var p := float(get_bg_v2_load_progress()["needed_percent"])
	if island_load_timer > 0.0:
		island_load_progress = lerpf(island_load_progress, p, 0.35)
	else:
		island_load_progress = p


func is_island_load_overlay_active() -> bool:
	return island_load_timer > 0.0


func _bg_v2_screen_rect(cam_x: float) -> Rect2:
	# 실제 화면(논리) 영역 — 화면 고정 프레이밍(소나무 가지·전경 갈대·천체)에 사용
	var vw := 1280.0
	var vh := 720.0
	if not is_headless_test and get_viewport() != null:
		vw = get_viewport_rect().size.x
		vh = get_viewport_rect().size.y
	return Rect2(cam_x - vw * 0.5, 360.0 - vh * 0.5, vw, vh)


func _bg_v2_grade(layer: String, season_idx: int = -1, winter_flag: bool = false) -> Dictionary:
	var m := Color(1.0, 1.0, 1.0)
	var ov := Color(0.0, 0.0, 0.0, 0.0)
	var alpha := 1.0
	match phase:
		Phase.DAY:
			match layer:
				"far": m = Color(1.90, 2.05, 2.20); ov = Color(0.66, 0.80, 0.94, 0.22)
				"near": m = Color(1.80, 1.95, 2.05); ov = Color(0.66, 0.80, 0.94, 0.12)
				"pine": m = Color(1.35, 1.48, 1.42)
				"frame": m = Color(1.50, 1.58, 1.52)
				"ground": m = Color(1.02, 1.04, 0.98)
				"water": m = Color(1.30, 1.86, 1.60); ov = Color(0.14, 0.44, 0.46, 0.10)
				"reflect": alpha = 0.25
				"reeds": m = Color(1.45, 1.55, 1.48)
		Phase.DUSK_WARNING:
			match layer:
				"sky": m = Color(0.92, 0.74, 0.70); ov = Color(0.90, 0.42, 0.20, 0.08)
				"moon": m = Color(1.10, 0.90, 0.75); alpha = 0.90
				"far": m = Color(1.08, 0.80, 0.82)
				"near": m = Color(0.95, 0.72, 0.70)
				"pine": m = Color(0.62, 0.55, 0.55)
				"frame": m = Color(0.66, 0.58, 0.58)
				"ground": m = Color(0.55, 0.48, 0.44)
				"water": m = Color(1.05, 0.86, 0.86)
				"reflect": alpha = 0.70
				"reeds": m = Color(0.66, 0.58, 0.58)
		Phase.DAWN_SUMMARY:
			match layer:
				"sky": m = Color(1.50, 1.25, 1.35); ov = Color(0.95, 0.60, 0.55, 0.14)
				"moon": m = Color(1.15, 1.00, 0.90); alpha = 0.75
				"far": m = Color(1.45, 1.22, 1.35); ov = Color(0.92, 0.68, 0.62, 0.10)
				"near": m = Color(1.30, 1.10, 1.15)
				"pine": m = Color(0.98, 0.88, 0.95)
				"frame": m = Color(1.05, 0.95, 1.00)
				"ground": m = Color(0.72, 0.66, 0.68)
				"water": m = Color(1.25, 1.12, 1.28)
				"reflect": alpha = 0.50
				"reeds": m = Color(1.00, 0.90, 0.95)
		_:  # Phase.NIGHT (기본 밤-황혼 베이스)
			match layer:
				"far": m = Color(0.92, 0.93, 1.08)
				"near": m = Color(0.84, 0.88, 1.00)
				"pine": m = Color(0.72, 0.80, 0.86)
				"frame": m = Color(0.74, 0.80, 0.86)
				"ground": m = Color(0.40, 0.47, 0.48)
				"water": m = Color(0.90, 0.92, 1.00)
				"reflect": alpha = 0.85
				"reeds": m = Color(0.72, 0.80, 0.86)
	if season_idx < 0:
		season_idx = get_season_index()
	if winter_flag or season_idx == 3:
		match layer:
			"pine", "frame":
				m = Color(m.r * 0.86, m.g * 0.92, m.b * 1.02)
			"reeds":
				m = Color(m.r * 0.90, m.g * 0.95, m.b * 1.05)
			"ground":
				m = Color(m.r * 1.28, m.g * 1.30, m.b * 1.38)
				ov = Color(0.90, 0.94, 1.00, 0.16)
	elif season_idx == 2:
		match layer:
			"pine", "frame", "reeds":
				m = Color(m.r * 1.08, m.g * 0.88, m.b * 0.66)
			"ground":
				m = Color(m.r * 1.02, m.g * 0.86, m.b * 0.64)
	# 붉은 달 밤: 핏빛 하늘·달
	if phase == Phase.NIGHT and is_blood_moon_night():
		match layer:
			"sky":
				m = Color(m.r * 1.15, m.g * 0.55, m.b * 0.55)
				ov = Color(0.50, 0.06, 0.08, 0.22)
			"moon":
				m = Color(m.r * 1.35, m.g * 0.45, m.b * 0.38)
			"far": m = Color(m.r * 0.95, m.g * 0.55, m.b * 0.62)
			"near": m = Color(m.r * 0.90, m.g * 0.50, m.b * 0.55)
			"pine", "frame": m = Color(m.r * 0.85, m.g * 0.55, m.b * 0.55)
			"ground": m = Color(m.r * 0.90, m.g * 0.65, m.b * 0.62)
			"water", "reflect": m = Color(m.r * 0.95, m.g * 0.60, m.b * 0.62)
	# Sprint 35: 섬별 색감 v2 — 기존 modulate에 은은한 틴트를 곱한다 (새 draw call 없음)
	#  낮·황혼·새벽 = day_tint · 밤(땅·산·숲·물) = night_tint · 밤 하늘·달 = night_sky_tint(깊은 남색 유지)
	var ig := _bg_v2_island_grade_for_current()
	var tint: Color = ig["tint"]
	if phase == Phase.NIGHT and (layer == "sky" or layer == "moon"):
		tint = ig["night_sky_tint"]
	m = Color(m.r * tint.r, m.g * tint.g, m.b * tint.b)
	return {"mod": m, "ov": ov, "alpha": alpha}


var _bg_ig_cache_region := -999
var _bg_ig_cache_phase := -1
var _bg_ig_cache: Dictionary = {}


func _bg_v2_island_grade_for_current() -> Dictionary:
	# _bg_v2_grade 핫패스용 캐시 — 섬/시간대가 바뀔 때만 재계산 (프레임 비용 0에 가깝게)
	if _bg_ig_cache_region != region_idx or _bg_ig_cache_phase != int(phase):
		_bg_ig_cache = get_bg_v2_island_grade(region_idx, _phase_kind_name())
		_bg_ig_cache_region = region_idx
		_bg_ig_cache_phase = int(phase)
	return _bg_ig_cache


func _phase_kind_name() -> String:
	match phase:
		Phase.DAY:
			return "day"
		Phase.DUSK_WARNING:
			return "dusk"
		Phase.DAWN_SUMMARY:
			return "dawn"
	return "night"


func _normalize_tone(c: Color) -> Color:
	# 색조의 루마를 1.0으로 정규화 — 밝기를 그대로 두고 색조만 바꾸는 멀티플라이어
	var l := 0.299 * c.r + 0.587 * c.g + 0.114 * c.b
	if l <= 0.001:
		return Color(1.0, 1.0, 1.0)
	return Color(c.r / l, c.g / l, c.b / l)


func get_bg_v2_island_grade(region_index: int = -1, phase_kind: String = "") -> Dictionary:
	# Sprint 35: 섬별 배경 v2 색감의 순수 헬퍼 (노드 상태 변경 없음)
	#  data/balance.json 의 regions[i].bg_profile.accent 색감 + bg_v2_island_grade 강도에서 파생
	#  결과: tone(정규화 색조) · day_tint · night_tint(땅·산·숲·물) · night_sky_tint(밤 하늘·달, 깊은 남색 유지)
	var regs: Array = balance.data.get("regions", []) if balance != null else []
	if regs.is_empty():
		return {"index": 0, "tone": Color(1.0, 1.0, 1.0), "day_tint": Color(1.0, 1.0, 1.0), "night_tint": Color(1.0, 1.0, 1.0), "night_sky_tint": Color(0.88, 0.97, 1.10), "phase": "day"}
	var ri := clampi(region_index if region_index >= 0 else region_idx, 0, regs.size() - 1)
	var reg: Dictionary = regs[ri] if regs[ri] is Dictionary else {}
	var bp_v: Variant = reg.get("bg_profile", {})
	var bp: Dictionary = bp_v if bp_v is Dictionary else {}
	var acc_v: Variant = bp.get("accent", [0.72, 0.82, 0.88])
	var acc: Array = acc_v if acc_v is Array else [0.72, 0.82, 0.88]
	var acc_col := Color(float(acc[0]), float(acc[1]), float(acc[2])) if acc.size() >= 3 else Color(0.72, 0.82, 0.88)
	var tone := _normalize_tone(acc_col)
	var gcfg_v: Variant = balance.data.get("bg_v2_island_grade", {}) if balance != null else {}
	var gcfg: Dictionary = gcfg_v if gcfg_v is Dictionary else {}
	var day_s := float(gcfg.get("day_strength", 0.55))
	var night_s := float(gcfg.get("night_strength", 0.36))
	var cool_v: Variant = gcfg.get("night_sky_cool", [0.88, 0.97, 1.10])
	var cool_arr: Array = cool_v if cool_v is Array else [0.88, 0.97, 1.10]
	var cool := Color(float(cool_arr[0]), float(cool_arr[1]), float(cool_arr[2])) if cool_arr.size() >= 3 else Color(0.88, 0.97, 1.10)
	var sky_mix := float(gcfg.get("night_sky_accent_mix", 0.12))
	var sky_luma := float(gcfg.get("night_sky_luma", 0.96))
	var pk := phase_kind if phase_kind != "" else _phase_kind_name()
	var day_tint := Color(1.0 + (tone.r - 1.0) * day_s, 1.0 + (tone.g - 1.0) * day_s, 1.0 + (tone.b - 1.0) * day_s)
	var night_tint := Color(1.0 + (tone.r - 1.0) * night_s, 1.0 + (tone.g - 1.0) * night_s, 1.0 + (tone.b - 1.0) * night_s)
	# 밤하늘은 섬과 무관하게 깊은 남색 유지 — 쿨톤에 섬 accent를 아주 약하게만 섞는다
	var nsky_n := _normalize_tone(cool.lerp(tone, sky_mix))
	var night_sky_tint := Color(nsky_n.r * sky_luma, nsky_n.g * sky_luma, nsky_n.b * sky_luma)
	return {
		"index": ri, "tone": tone, "day_tint": day_tint, "night_tint": night_tint,
		"night_sky_tint": night_sky_tint, "phase": pk,
		"tint": (night_tint if pk == "night" else day_tint),
	}


func _bg_v2_tile_first_x(w: float, parallax: float, cam_x: float, view_l: float, drift: float = 0.0) -> float:
	var scroll := cam_x * parallax + drift
	return floorf((view_l - scroll) / w) * w + scroll


func _bg_v2_tile_cover_x(w: float, parallax: float, cam_x: float, view_l: float, view_r: float) -> Vector2:
	# 타일링이 view_l..view_r 를 빈틈없이 덮는지 계산 (좌우 비침 0 검증용)
	var scroll := cam_x * parallax
	var x0 := floorf((view_l - scroll) / w) * w + scroll
	var n := int(ceil((view_r - x0) / w))
	return Vector2(x0, x0 + float(maxi(1, n)) * w)


func _bg_v2_tile(tex_key: String, y_top: float, parallax: float, cam_x: float, view_l: float, view_r: float, mod_col: Color, alpha: float = 1.0, drift: float = 0.0) -> void:
	if not bg_v2_tex.has(tex_key):
		return
	var tex: Texture2D = bg_v2_tex[tex_key]
	var ts := tex.get_size()
	var w := ts.x
	var h := ts.y
	var x := _bg_v2_tile_first_x(w, parallax, cam_x, view_l, drift)
	var col := Color(mod_col.r, mod_col.g, mod_col.b, mod_col.a * alpha)
	while x < view_r:
		draw_texture_rect(tex, Rect2(x, y_top, w, h), false, col)
		bg_v2_frame_draws += 1
		x += w


func _bg_v2_sky_key() -> String:
	return "sky_day" if phase == Phase.DAY else "sky"


func _draw_bg_v2_sky(cam_x: float, view_l: float, view_r: float) -> void:
	var g := _bg_v2_grade("sky")
	var sky_key := _bg_v2_sky_key()
	if not bg_v2_tex.has(sky_key):
		# 지연 자산이 아직 없으면 먼저 요청하고, 그동안 낮 하늘로 대체한다 (빈 하늘 방지)
		request_bg_v2_texture(sky_key)
		if not bg_v2_tex.has(sky_key):
			sky_key = "sky_day"
	var y_top := float(BG_V2_LAYOUT["sky_top"])
	_bg_v2_tile(sky_key, y_top, float(BG_V2_PARALLAX["sky"]), cam_x, view_l, view_r, g["mod"])
	var ov: Color = g["ov"]
	if ov.a > 0.001:
		draw_rect(Rect2(view_l, y_top, view_r - view_l, ground_y + 40.0 - y_top), ov)
	var gm := _bg_v2_grade("moon")
	var cel: Vector2 = BG_V2_CELESTIAL["sun"] if phase == Phase.DAY else BG_V2_CELESTIAL["moon"]
	var key := "sun" if phase == Phase.DAY else "moon"
	if bg_v2_tex.has(key):
		var ctex: Texture2D = bg_v2_tex[key]
		var cs := ctex.get_size()
		var cc := Color(gm["mod"].r, gm["mod"].g, gm["mod"].b, gm["alpha"])
		draw_texture_rect(ctex, Rect2(cam_x + cel.x - cs.x * 0.5, cel.y - cs.y * 0.5, cs.x, cs.y), false, cc)
		bg_v2_frame_draws += 1
	# 보복 웨이브 중 하늘 붉어짐
	if retaliation_timer > 0.0:
		var rt_cfg: Dictionary = balance.get_value("wave_scaling", "retaliation", {})
		var rt_a := clampf(retaliation_timer / maxf(0.1, float(rt_cfg.get("sky_red_sec", 7.0))), 0.0, 1.0)
		draw_rect(Rect2(view_l, y_top, view_r - view_l, ground_y + 40.0 - y_top), Color(0.54, 0.08, 0.08, 0.42 * rt_a))


func _draw_bg_v2_mountains(cam_x: float, view_l: float, view_r: float) -> void:
	var gf := _bg_v2_grade("far")
	var y_far := float(BG_V2_LAYOUT["mtn_far_top"])
	_bg_v2_tile("mtn_far", y_far, float(BG_V2_PARALLAX["mtn_far"]), cam_x, view_l, view_r, gf["mod"])
	var ovf: Color = gf["ov"]
	if ovf.a > 0.001:
		draw_rect(Rect2(view_l, y_far, view_r - view_l, 420.0), ovf)
	var gn := _bg_v2_grade("near")
	var y_near := float(BG_V2_LAYOUT["mtn_near_top"])
	_bg_v2_tile("mtn_near", y_near, float(BG_V2_PARALLAX["mtn_near"]), cam_x, view_l, view_r, gn["mod"])
	var ovn: Color = gn["ov"]
	if ovn.a > 0.001:
		draw_rect(Rect2(view_l, y_near, view_r - view_l, 330.0), ovn)


func _draw_bg_v2_pine_mid(cam_x: float, view_l: float, view_r: float) -> void:
	var g := _bg_v2_grade("pine")
	_bg_v2_tile("pine_mid", float(BG_V2_LAYOUT["pine_mid_top"]), float(BG_V2_PARALLAX["pine_mid"]), cam_x, view_l, view_r, g["mod"])
	# Sprint 33 (가독성 패스): 중경 소나무숲 앞 옅은 안개 띠 — 플레이 레이어 뒤를 비워 캐릭터가 떠 보이게
	var fog := _read_pine_fog_col()
	var y0 := READ_PINE_FOG_TOP
	var y1 := READ_PINE_FOG_BOTTOM
	var bands := 3
	for bi in range(bands):
		var t0 := float(bi) / float(bands)
		var t1 := float(bi + 1) / float(bands)
		var a0 := fog.a * (0.30 + 0.70 * t0 * t0)
		var a1 := fog.a * (0.30 + 0.70 * t1 * t1)
		var ym := y0 + (y1 - y0) * (t0 + t1) * 0.5
		var bh := (y1 - y0) / float(bands) + 1.0
		draw_rect(Rect2(view_l, ym - bh * 0.5, view_r - view_l, bh), Color(fog.r, fog.g, fog.b, (a0 + a1) * 0.5))


func _draw_bg_v2_pine_frame(cam_x: float, view_l: float) -> void:
	# 화면 좌상단·우상단을 감싸는 소나무 가지(화면 고정, 본진·하늘 시야는 가리지 않음)
	if not bg_v2_tex.has("pine_frame_l") or not bg_v2_tex.has("pine_frame_r"):
		return
	var g := _bg_v2_grade("frame")
	var scr := _bg_v2_screen_rect(cam_x)
	var tl: Texture2D = bg_v2_tex["pine_frame_l"]
	var tr: Texture2D = bg_v2_tex["pine_frame_r"]
	var sl := tl.get_size()
	var sr := tr.get_size()
	var y := scr.position.y - BG_V2_FRAME_OFFSET.y
	var col: Color = g["mod"]
	draw_texture_rect(tl, Rect2(scr.position.x - BG_V2_FRAME_OFFSET.x, y, sl.x, sl.y), false, col)
	draw_texture_rect(tr, Rect2(scr.position.x + scr.size.x - sr.x + BG_V2_FRAME_OFFSET.x, y, sr.x, sr.y), false, col)
	bg_v2_frame_draws += 2


func _draw_bg_v2_ground(cam_x: float, view_l: float, view_r: float, season_idx: int, winter_flag: bool) -> void:
	var g := _bg_v2_grade("ground", season_idx, winter_flag)
	var y_top := float(BG_V2_LAYOUT["ground_top"])
	_bg_v2_tile("ground", y_top, float(BG_V2_PARALLAX["ground"]), cam_x, view_l, view_r, g["mod"])
	var ov: Color = g["ov"]
	if ov.a > 0.001:
		draw_rect(Rect2(view_l, ground_y - 10.0, view_r - view_l, 62.0), ov)


func _draw_bg_v2_water(cam_x: float, view_l: float, view_r: float) -> void:
	var wy := water_y
	if wy >= 720.0:
		return
	var gw := _bg_v2_grade("water")
	_bg_v2_tile("water", wy, float(BG_V2_PARALLAX["water"]), cam_x, view_l, view_r, gw["mod"])
	var wov: Color = gw["ov"]
	if wov.a > 0.001:
		draw_rect(Rect2(view_l, wy, view_r - view_l, 232.0), wov)
	# 정적 반사 텍스처 + 값싼 물결 왜곡: 가로 띠 4개를 사인 오프셋만큼 밀어 그린다 (매 프레임 재렌더 없음)
	var gr := _bg_v2_grade("reflect")
	if bg_v2_tex.has("reflect"):
		var rtex: Texture2D = bg_v2_tex["reflect"]
		var rs := rtex.get_size()
		var strips := 4
		var sh := rs.y / float(strips)
		var rcol := Color(gr["mod"].r, gr["mod"].g, gr["mod"].b, gr["alpha"])
		var scroll := cam_x * float(BG_V2_PARALLAX["reflect"])
		for s in range(strips):
			var off := sin(water_time * 1.5 + float(s) * 1.4) * (2.0 + float(s) * 1.2)
			var x := floorf((view_l - scroll) / rs.x) * rs.x + scroll + off
			var sy := float(s) * sh
			while x < view_r + 8.0:
				draw_texture_rect_region(rtex, Rect2(x, wy + sy, rs.x, sh), Rect2(0.0, sy, rs.x, sh), rcol)
				bg_v2_frame_draws += 1
				x += rs.x
	# Sprint 33 (가독성 패스 · seq 205②): 밤 물의 달빛·등불 수직 반사 줄기 — 잔물결 따라 끊어지는 세로 기둥
	if phase == Phase.NIGHT:
		_draw_bg_v2_water_night_streaks(cam_x, view_l, view_r, wy)
	# 물가 어두운 턱 + 포말
	draw_rect(Rect2(view_l, wy - 3.5, view_r - view_l, 3.5), Color(0.05, 0.06, 0.10, 0.55))
	var foam := 0.65 + 0.25 * sin(water_time * 2.2)
	draw_rect(Rect2(view_l, wy - 1.5, view_r - view_l, 2.6), Color(0.84, 0.93, 0.96, 0.26 * foam))
	# 달빛/등불 반짝임 — 물 위를 천천히 흐르는 짧은 하이라이트
	var view_w := view_r - view_l
	var spark_a := 0.30 if phase != Phase.NIGHT else 0.26
	var spark_col := Color(1.0, 0.90, 0.62) if phase != Phase.DAY else Color(1.0, 0.98, 0.90)
	if phase == Phase.NIGHT:
		spark_col = Color(0.86, 0.90, 1.0)
	for i in range(14):
		var gx := view_l + fmod(float(i * 173 + 41) + water_time * (10.0 + float(i % 3) * 4.0), view_w)
		var gy := wy + 6.0 + float((i * 47) % 76)
		var tw := 0.5 + 0.5 * sin(water_time * 2.1 + float(i) * 1.7)
		draw_rect(Rect2(gx, gy, 8.0 + float(i % 3) * 5.0, 1.6), Color(spark_col.r, spark_col.g, spark_col.b, spark_a * tw))


func get_water_night_streak_sources(cam_x: float, view_l: float, view_r: float) -> Array:
	# 밤 물 반사 줄기 광원: 달(cam_x+230) + 화면 안 횃불(따뜻한 등불) — 테스트·계측용으로 분리
	var out: Array = []
	var wx := cam_x + float(BG_V2_CELESTIAL["moon"].x)
	if wx >= view_l - 80.0 and wx <= view_r + 80.0:
		out.append({"kind": "moon", "x": wx, "width": 74.0, "color": READ_WATER_STREAK_MOON})
	if phase == Phase.NIGHT:
		var tl := get_torches()
		var lamp_n := 0
		for i in range(tl.size()):
			var tr: Dictionary = tl[i]
			var kind := str(tr.get("kind", "warm"))
			if kind != "warm" and kind != "camp":
				continue
			var tx := float(tr["x"])
			if tx < view_l - 40.0 or tx > view_r + 40.0:
				continue
			if absf(tx - wx) < 70.0:
				continue
			out.append({"kind": "lamp", "x": tx, "width": 32.0, "color": READ_WATER_STREAK_LAMP, "idx": i})
			lamp_n += 1
			if lamp_n >= 4:
				break
	return out


func _draw_bg_v2_water_night_streaks(cam_x: float, view_l: float, view_r: float, wy: float) -> void:
	var srcs := get_water_night_streak_sources(cam_x, view_l, view_r)
	for si in range(srcs.size()):
		var srec: Dictionary = srcs[si]
		var sx := float(srec["x"])
		var base_w := float(srec["width"])
		var scol: Color = srec["color"]
		var is_lamp := str(srec["kind"]) == "lamp"
		var segs := 7 if not is_lamp else 6
		var reach := READ_WATER_STREAK_REACH if not is_lamp else READ_WATER_STREAK_REACH * 0.72
		var flick := 1.0
		if is_lamp:
			flick = 0.72 + 0.28 * get_torch_flicker(int(srec.get("idx", 0)))
		for k in range(segs):
			var frac := float(k) / float(segs)
			var yy := wy + 5.0 + frac * reach
			var wob := sin(water_time * 2.2 + float(k) * 0.95 + sx * 0.011) * (2.5 + frac * 7.0)
			var ww := base_w * (1.0 - frac * 0.30) * (0.72 + 0.28 * sin(water_time * 1.9 + float(k) * 1.3 + sx * 0.02))
			var a := scol.a * flick * (0.95 - frac * 0.62) * (0.55 + 0.45 * absf(sin(water_time * 2.4 + float(k) * 1.6 + sx * 0.03)))
			if k == 0:
				a = scol.a * flick
			_read_stats_inc("streak")
			draw_rect(Rect2(sx - ww * 0.5 + wob, yy, ww, 2.6), Color(scol.r, scol.g, scol.b, clampf(a, 0.0, 0.85)))
		# 중심 하이라이트 1줄 (달빛은 가늘고 밝게)
		if not is_lamp:
			_read_stats_inc("streak")
			draw_rect(Rect2(sx - base_w * 0.12 + sin(water_time * 2.0) * 3.0, wy + 8.0, base_w * 0.24, 30.0), Color(0.94, 0.96, 1.0, 0.16))


func _draw_bg_v2_reeds(cam_x: float, view_l: float, view_r: float) -> void:
	var g := _bg_v2_grade("reeds")
	var scr := _bg_v2_screen_rect(cam_x)
	var bottom := scr.position.y + scr.size.y
	# 월드 패럴랙스(f=1.15) 풀띠 + 화면 좌우 하단 갈대 단지
	_bg_v2_tile("reeds_fringe", bottom - 60.0, float(BG_V2_PARALLAX["reeds_fringe"]), cam_x, view_l, view_r, g["mod"])
	if bg_v2_tex.has("reeds_l") and bg_v2_tex.has("reeds_r"):
		var tl: Texture2D = bg_v2_tex["reeds_l"]
		var tr: Texture2D = bg_v2_tex["reeds_r"]
		var sl := tl.get_size()
		var sr := tr.get_size()
		var col: Color = g["mod"]
		draw_texture_rect(tl, Rect2(scr.position.x - BG_V2_REEDS_INSET, bottom - sl.y + 4.0, sl.x, sl.y), false, col)
		draw_texture_rect(tr, Rect2(scr.position.x + scr.size.x - sr.x + BG_V2_REEDS_INSET, bottom - sr.y + 4.0, sr.x, sr.y), false, col)
		bg_v2_frame_draws += 2



func _draw_island_bg_layer(cam_x: float, view_l: float, view_w: float, sky_bot: Color, mtn_far: Color, mtn_mid: Color, mtn_near: Color) -> void:
	# Sprint 24: 섬마다 다른 원경 — 먼 바다·안개·성곽 실루엣·불탄 궁궐 등
	var bp := _get_bg_profile()
	var style := str(bp.get("style", "misty_exile"))
	var acc: Array = bp.get("accent", [0.72, 0.82, 0.88])
	var accent := Color(float(acc[0]), float(acc[1]), float(acc[2])) if acc.size() >= 3 else Color(0.72, 0.82, 0.88)
	var is_night := phase == Phase.NIGHT
	var dim_mul := 0.55 if is_night else (0.80 if phase == Phase.DUSK_WARNING or phase == Phase.DAWN_SUMMARY else 1.0)
	var horizon_y := ground_y - 84.0
	# 1) 먼 바다 / 안개 띠 (모든 섬 공통 수평선에 섬별 색)
	if bool(bp.get("sea_horizon", false)):
		var sea_top := accent.lerp(sky_bot, 0.55).darkened(1.0 - dim_mul)
		draw_rect(Rect2(view_l, horizon_y, view_w, ground_y - horizon_y), Color(sea_top.r, sea_top.g, sea_top.b, 0.55))
		for i in range(6):
			var wx := cam_x - 800.0 + fmod(float(i * 310) + water_time * (7.0 + float(i)), 1600.0)
			draw_rect(Rect2(wx, horizon_y + 10.0 + float(i % 3) * 9.0, 62.0, 2.0), Color(1.0, 1.0, 1.0, 0.10))
	match style:
		"misty_exile":
			# 유배도: 안개에 잠긴 먼 섬 + 표류하는 안개 3층 + 갈매기
			for i in range(3):
				var ix := cam_x - 620.0 + float(i) * 540.0 + fmod(cam_x * 0.05, 300.0)
				var ih := 46.0 + float((i * 23) % 30)
				draw_colored_polygon(PackedVector2Array([Vector2(ix - 120.0, horizon_y + 4.0), Vector2(ix - 30.0, horizon_y - ih), Vector2(ix + 70.0, horizon_y - ih * 0.6), Vector2(ix + 140.0, horizon_y + 4.0)]), Color(mtn_far.r, mtn_far.g, mtn_far.b, 0.55))
			for i in range(4):
				var fx := cam_x - 900.0 + fmod(float(i * 430) + anim_time * (6.0 + float(i) * 1.4), 1800.0)
				draw_rect(Rect2(fx, ground_y - 138.0 + float(i % 3) * 26.0, 300.0, 12.0), Color(0.86, 0.90, 0.94, 0.14 * float(bp.get("fog", 0.5)) / 0.5))
				draw_rect(Rect2(fx + 40.0, ground_y - 128.0 + float(i % 3) * 26.0, 190.0, 8.0), Color(0.86, 0.90, 0.94, 0.10))
			for i in range(3):
				var gx := cam_x - 300.0 + float(i) * 240.0 + sin(anim_time * 0.8 + float(i)) * 30.0
				var gy2 := 110.0 + float((i * 31) % 50)
				draw_line(Vector2(gx, gy2), Vector2(gx + 8.0, gy2 - 5.0), Color(0.94, 0.96, 1.0, 0.55), 1.4)
				draw_line(Vector2(gx + 8.0, gy2 - 5.0), Vector2(gx + 16.0, gy2), Color(0.94, 0.96, 1.0, 0.55), 1.4)
		"maple_hills":
			# 더 큰 섬: 붉은 단풍 능선 + 바위 봉우리
			for i in range(4):
				var hx := cam_x - 700.0 + float(i) * 450.0 + fmod(cam_x * 0.08, 260.0)
				var hh := 96.0 + float((i * 41) % 40)
				draw_colored_polygon(PackedVector2Array([Vector2(hx - 210.0, horizon_y + 6.0), Vector2(hx - 50.0, horizon_y - hh * 0.7), Vector2(hx + 30.0, horizon_y - hh), Vector2(hx + 120.0, horizon_y - hh * 0.55), Vector2(hx + 220.0, horizon_y + 6.0)]), Color(accent.r * dim_mul, accent.g * dim_mul, accent.b * dim_mul, 0.40))
			for i in range(5):
				var tx := cam_x - 640.0 + float(i) * 320.0 + fmod(cam_x * 0.12, 180.0)
				if _is_in_draw_view(tx, 200.0):
					draw_rect(Rect2(tx - 3.0, horizon_y - 8.0, 6.0, 40.0), Color(0.30, 0.20, 0.14, 0.75))
					draw_circle(Vector2(tx, horizon_y - 18.0), 28.0, Color(0.70 * dim_mul, 0.26 * dim_mul, 0.16 * dim_mul, 0.72))
					draw_circle(Vector2(tx - 18.0, horizon_y - 8.0), 16.0, Color(0.62 * dim_mul, 0.22 * dim_mul, 0.14 * dim_mul, 0.66))
		"ganghwa_mudflat":
			# 강화도: 갯벌 수평선 + 먼 섬성곽 실루엣 + 갈대 + 짙은 안개
			for i in range(10):
				var bcx := cam_x - 420.0 + float(i) * 96.0
				var bh2 := 20.0 + (12.0 if i % 2 == 0 else 0.0)
				draw_rect(Rect2(bcx, horizon_y - bh2, 72.0, bh2 + 6.0), Color(0.32 * dim_mul, 0.36 * dim_mul, 0.36 * dim_mul, 0.60))
			for i in range(6):
				var rx := cam_x - 720.0 + float(i) * 290.0
				for b in range(3):
					draw_line(Vector2(rx + float(b) * 7.0, ground_y), Vector2(rx + float(b) * 7.0 + sin(anim_time + float(b)) * 4.0, ground_y - 46.0 - float(b) * 6.0), Color(0.42, 0.48, 0.34, 0.7), 2.0)
			for i in range(4):
				var fx2 := cam_x - 880.0 + fmod(float(i * 470) + anim_time * (4.0 + float(i)), 1800.0)
				draw_rect(Rect2(fx2, ground_y - 110.0 + float(i % 2) * 30.0, 380.0, 14.0), Color(0.84, 0.90, 0.88, 0.18))
				draw_rect(Rect2(fx2 + 70.0, ground_y - 96.0 + float(i % 2) * 30.0, 240.0, 8.0), Color(0.84, 0.90, 0.88, 0.12))
		_:  # hanyang_ruins
			# 한양 본토: 불탄 궁궐·도시 지붕 실루엣 + 연기 기둥 + 재
			for i in range(6):
				var px := cam_x - 720.0 + float(i) * 280.0
				var bh3 := 46.0 + float((i * 31) % 36)
				draw_rect(Rect2(px - 60.0, horizon_y - bh3, 120.0, bh3 + 8.0), Color(0.20, 0.18, 0.18, 0.78))
				draw_colored_polygon(PackedVector2Array([Vector2(px - 78.0, horizon_y - bh3), Vector2(px - 18.0, horizon_y - bh3 - 26.0), Vector2(px + 12.0, horizon_y - bh3 - 18.0), Vector2(px + 70.0, horizon_y - bh3)]), Color(0.16, 0.14, 0.14, 0.85))
				draw_rect(Rect2(px + 24.0, horizon_y - bh3 - 34.0, 8.0, 26.0), Color(0.18, 0.16, 0.16, 0.85))
				draw_rect(Rect2(px - 26.0, horizon_y - 16.0, 12.0, 16.0), Color(0.92, 0.44, 0.18, 0.30 + 0.15 * sin(anim_time * 4.0 + float(i))))
			for i in range(3):
				var sx := cam_x - 500.0 + float(i) * 480.0
				draw_rect(Rect2(sx + sin(anim_time * 0.6 + float(i)) * 10.0, horizon_y - 130.0, 26.0, 50.0), Color(0.24, 0.22, 0.22, 0.22))
				draw_rect(Rect2(sx + 6.0 + sin(anim_time * 0.6 + float(i) + 1.0) * 14.0, horizon_y - 170.0, 18.0, 44.0), Color(0.24, 0.22, 0.22, 0.16))
	# 재·꽃잎 등 섬별 입자
	var parts := str(bp.get("particles", "mist"))
	if not is_night:
		for i in range(14):
			var pxx := cam_x - 760.0 + fmod(float(i * 211) + anim_time * (8.0 + float(i % 4) * 3.0) * (1.0 if parts != "mist" else -1.0) + 3000.0, 1520.0)
			var pyy := 80.0 + fmod(float((i * 83) % 380) + anim_time * (12.0 if parts != "mist" else 4.0), 380.0)
			var pc := accent
			if parts == "maple":
				pc = Color(0.88, 0.42, 0.20, 0.72)
			elif parts == "ash":
				pc = Color(0.72, 0.70, 0.68, 0.50)
			else:
				pc = Color(0.88, 0.94, 0.98, 0.35)
			if parts == "mist":
				draw_rect(Rect2(pxx, pyy, 34.0, 3.0), Color(pc.r, pc.g, pc.b, 0.16))
			else:
				draw_rect(Rect2(pxx, pyy, 4.0 if parts == "maple" else 3.0, 3.0), pc)


func _territory_boundary_tier(bx: float) -> int:
	for w in walls:
		if absf(float(w.get("x", 0.0)) - bx) < 1.5:
			return int(w.get("tier", 0))
	return 0


func get_territory_wall_material(tier: int) -> String:
	# 재질: 나무(울타리·목책 tier 0~1) vs 석재(돌성곽·성가퀴 tier 2~3)
	return "stone" if tier >= 2 else "wood"


func get_territory_wall_height(tier: int) -> float:
	var cw: Dictionary = balance.get_value("territory", "castle_wall", {}) if balance.get_value("territory", "castle_wall", {}) is Dictionary else {}
	var hs: Array = cw.get("height_by_tier", [26.0, 46.0, 70.0, 104.0])
	return float(hs[clampi(tier, 0, hs.size() - 1)])


func get_territory_wall_style() -> Dictionary:
	# Sprint 24: 영토 구분 = 배경 성벽 (지면 색칠 X) — 경계 성벽 티어로 재질·높이 결정
	var tb := get_territory_bounds()
	var lt := _territory_boundary_tier(tb.x)
	var rt := _territory_boundary_tier(tb.y)
	var tier := maxi(lt, rt)
	var cw: Dictionary = balance.get_value("territory", "castle_wall", {}) if balance.get_value("territory", "castle_wall", {}) is Dictionary else {}
	var ths: Array = cw.get("tower_height_by_tier", [34.0, 58.0, 88.0, 128.0])
	var mats: Dictionary = cw.get("materials", {}) if cw.get("materials", {}) is Dictionary else {}
	var mat := get_territory_wall_material(tier)
	return {
		"bounds": tb,
		"left_tier": lt,
		"right_tier": rt,
		"tier": tier,
		"material": mat,
		"material_label": str(mats.get(mat, "나무 성벽" if mat == "wood" else "석재 성벽")),
		"height": get_territory_wall_height(tier),
		"left_height": get_territory_wall_height(lt),
		"right_height": get_territory_wall_height(rt),
		"tower_height": float(ths[clampi(tier, 0, ths.size() - 1)]),
		"ground_tint": bool(balance.get_value("territory", "ground_tint", false)),
	}


func get_territory_wall_summary_text() -> String:
	var st := get_territory_wall_style()
	return "%s · %d단계(좌 %d / 우 %d) · 높이 %.0fpx" % [str(st["material_label"]), int(st["tier"]), int(st["left_tier"]), int(st["right_tier"]), float(st["height"])]


func _draw_territory_tower(bx: float, tier: int, side: int, dim: float) -> void:
	var cw: Dictionary = balance.get_value("territory", "castle_wall", {}) if balance.get_value("territory", "castle_wall", {}) is Dictionary else {}
	var ths: Array = cw.get("tower_height_by_tier", [34.0, 58.0, 88.0, 128.0])
	var tw := float(cw.get("tower_width", 46.0))
	var th := float(ths[clampi(tier, 0, ths.size() - 1)])
	var mat := get_territory_wall_material(tier)
	var base_y := ground_y + 2.0
	if mat == "wood":
		var wd := Color(0.50 * dim, 0.36 * dim, 0.20 * dim)
		var wl := Color(0.64 * dim, 0.48 * dim, 0.28 * dim)
		draw_rect(Rect2(bx - tw * 0.5, base_y - th, tw, th), wd)
		draw_rect(Rect2(bx - tw * 0.5, base_y - th, tw * 0.28, th), wl)
		for k in range(3):
			var px := bx - tw * 0.5 + float(k) * (tw / 3.0)
			draw_rect(Rect2(px, base_y - th - 8.0, tw / 3.0 - 2.0, 8.0), wd)
		draw_rect(Rect2(bx - tw * 0.5 - 5.0, base_y - th - 2.0, tw + 10.0, 5.0), wl)
	else:
		var stn := Color(0.54 * dim, 0.55 * dim, 0.60 * dim)
		var stn_d := Color(0.42 * dim, 0.43 * dim, 0.48 * dim)
		var stn_l := Color(0.68 * dim, 0.70 * dim, 0.76 * dim)
		draw_rect(Rect2(bx - tw * 0.5, base_y - th, tw, th), stn)
		draw_rect(Rect2(bx - tw * 0.5, base_y - th, tw * 0.30, th), stn_d)
		draw_rect(Rect2(bx + tw * 0.5 - 8.0, base_y - th, 8.0, th), stn_l)
		for k in range(4):
			var tcx := bx - tw * 0.5 + float(k) * (tw / 4.0) + 2.0
			draw_rect(Rect2(tcx, base_y - th - 9.0, tw / 4.0 - 4.0, 9.0), stn)
			draw_rect(Rect2(tcx, base_y - th - 9.0, tw / 4.0 - 4.0, 2.0), stn_l)
		# 아치문
		draw_rect(Rect2(bx - 8.0, base_y - 22.0, 16.0, 22.0), Color(0.14 * dim, 0.12 * dim, 0.12 * dim, 0.9))
		if tier >= 3:
			draw_rect(Rect2(bx - tw * 0.5 - 6.0, base_y - th * 0.55, 6.0, th * 0.55), stn_d)
			draw_rect(Rect2(bx + tw * 0.5, base_y - th * 0.55, 6.0, th * 0.55), stn_d)
	# Sprint 31 (39번): 성루 단청 띠 (2단계 이상 — 성문·망루 포인트)
	if tier >= 2:
		_draw_dancheong_eave(bx - tw * 0.5 + 4.0, base_y - th - 0.5, tw - 8.0, _s31_static_dim() * 0.95)
	# 깃발
	var pole_h := 26.0 + float(tier) * 6.0
	draw_line(Vector2(bx, base_y - th - 4.0), Vector2(bx, base_y - th - 4.0 - pole_h), Color(0.30 * dim, 0.24 * dim, 0.16 * dim), 2.0)
	var fc := Color(0.86 * dim, 0.26 * dim, 0.22 * dim) if side < 0 else Color(0.24 * dim, 0.44 * dim, 0.78 * dim)
	if tier <= 0:
		fc = Color(0.70 * dim, 0.62 * dim, 0.46 * dim)
	draw_colored_polygon(PackedVector2Array([Vector2(bx, base_y - th - 4.0 - pole_h), Vector2(bx + float(-side) * 18.0, base_y - th - pole_h + 6.0), Vector2(bx, base_y - th - pole_h + 13.0)]), fc)


func _draw_territory(view_l: float, view_w: float) -> void:
	# Sprint 24: 11) 영토는 지면 색칠 대신 배경 성벽으로 표시한다 — 나무(목책)/석재(성가퀴)·티어별 높이
	var st := get_territory_wall_style()
	if bool(st.get("ground_tint", false)):
		# (구 방식 호환 설정이 켜졌을 때만) 지면 색칠
		var tcfg: Dictionary = balance.data.get("territory", {}) if balance.data.get("territory", {}) is Dictionary else {}
		var tb0: Vector2 = st["bounds"]
		var it: Array = tcfg.get("inside_tint", [0.99, 0.88, 0.46])
		draw_rect(Rect2(maxf(view_l, tb0.x), ground_y, maxf(0.0, minf(view_l + view_w, tb0.y) - maxf(view_l, tb0.x)), 50.0), Color(float(it[0]), float(it[1]), float(it[2]), float(tcfg.get("inside_alpha", 0.16))))
		return
	var tb: Vector2 = st["bounds"]
	var view_r := view_l + view_w
	var tier := int(st["tier"])
	var mat := str(st["material"])
	var dim := 1.0
	if phase == Phase.NIGHT:
		dim = 0.50
	elif phase == Phase.DUSK_WARNING:
		dim = 0.74
	elif phase == Phase.DAWN_SUMMARY:
		dim = 0.80
	elif is_blood_moon_night():
		dim = 0.55
	var cw: Dictionary = balance.get_value("territory", "castle_wall", {}) if balance.get_value("territory", "castle_wall", {}) is Dictionary else {}
	var seg := maxf(24.0, float(cw.get("segment_px", 92.0)))
	var h := float(st["height"])
	var x1 := maxf(view_l, tb.x)
	var x2 := minf(view_r, tb.y)
	var base_y := ground_y + 3.0
	# ----- 배경 성벽 본체 (영토 구간) -----
	if x2 > x1:
		if mat == "wood":
			var wood := Color(0.46 * dim, 0.33 * dim, 0.18 * dim)
			var wood_d := Color(0.34 * dim, 0.24 * dim, 0.13 * dim)
			var wood_l := Color(0.62 * dim, 0.46 * dim, 0.26 * dim)
			if tier <= 0:
				# 낮은 나무 울타리
				var px := x1 - fmod(x1, 20.0)
				while px < x2:
					if px >= x1:
						draw_rect(Rect2(px, base_y - h, 8.0, h), wood)
						draw_rect(Rect2(px, base_y - h, 8.0, 4.0), wood_l)
					px += 20.0
				draw_rect(Rect2(x1, base_y - h * 0.55, x2 - x1, 4.0), wood_d)
			else:
				# 통나무 목책
				draw_rect(Rect2(x1, base_y - h * 0.82, x2 - x1, h * 0.82), wood_d)
				var lx := x1 - fmod(x1, 16.0)
				while lx < x2:
					var lxl := maxf(lx, x1)
					var lxr := minf(lx + 13.0, x2)
					if lxr > lxl:
						var lhh := h * (0.88 + 0.12 * float(absi(int(lx / 16.0)) % 3) / 2.0)
						draw_rect(Rect2(lxl, base_y - lhh, lxr - lxl, lhh), wood)
						draw_rect(Rect2(lxl, base_y - lhh, lxr - lxl, 5.0), wood_l)
						# 뾰족 끝
						draw_colored_polygon(PackedVector2Array([Vector2(lxl, base_y - lhh), Vector2((lxl + lxr) * 0.5, base_y - lhh - 8.0), Vector2(lxr, base_y - lhh)]), wood_l)
					lx += 16.0
				# 가로 목책과 밧줄
				draw_rect(Rect2(x1, base_y - h * 0.66, x2 - x1, 5.0), wood_l)
				draw_rect(Rect2(x1, base_y - h * 0.34, x2 - x1, 4.0), wood_d)
		else:
			# 석재 성벽 (돌성곽 + 성가퀴)
			var stone := Color(0.54 * dim, 0.55 * dim, 0.60 * dim)
			var stone_d := Color(0.40 * dim, 0.41 * dim, 0.46 * dim)
			var stone_l := Color(0.68 * dim, 0.70 * dim, 0.76 * dim)
			draw_rect(Rect2(x1, base_y - h, x2 - x1, h), stone)
			draw_rect(Rect2(x1, base_y - h * 0.30, x2 - x1, h * 0.30), stone_d)
			# 성가퀴 (메룬) — 상단 요철
			var mx := x1 - fmod(x1, 26.0)
			while mx < x2:
				var mxl := maxf(mx, x1)
				var mxr := minf(mx + 15.0, x2)
				if mxr > mxl:
					draw_rect(Rect2(mxl, base_y - h - 10.0, mxr - mxl, 10.0), stone)
					draw_rect(Rect2(mxl, base_y - h - 10.0, mxr - mxl, 2.5), stone_l)
				mx += 26.0
			# 돌 블록 결
			var by := base_y - h + 12.0
			var row_i := 0
			while by < base_y - 4.0:
				var bx0 := x1 + (14.0 if row_i % 2 == 0 else 0.0)
				draw_line(Vector2(x1, by), Vector2(x2, by), Color(0.34 * dim, 0.35 * dim, 0.40 * dim, 0.45), 1.2)
				while bx0 < x2:
					if bx0 >= x1:
						draw_line(Vector2(bx0, by), Vector2(bx0, minf(base_y, by + 16.0)), Color(0.34 * dim, 0.35 * dim, 0.40 * dim, 0.38), 1.0)
					bx0 += 30.0
				by += 17.0
				row_i += 1
			# 화살 구멍
			var sx0 := x1 - fmod(x1, 180.0)
			while sx0 < x2:
				if sx0 >= x1:
					draw_rect(Rect2(sx0 + 40.0, base_y - h * 0.66, 4.0, 14.0), Color(0.10 * dim, 0.10 * dim, 0.12 * dim))
				sx0 += 180.0
			if tier >= 3:
				# 대석성: 부축벽 · 깃발 · 횃불 화로
				var bxp := x1 - fmod(x1, 320.0)
				while bxp < x2:
					if bxp >= x1:
						draw_rect(Rect2(bxp - 9.0, base_y - h * 0.78, 18.0, h * 0.78), stone_d)
						draw_rect(Rect2(bxp - 9.0, base_y - h * 0.78, 5.0, h * 0.78), stone_l)
					bxp += 320.0
				var fbx := x1 - fmod(x1, float(cw.get("banner_every_px", 460.0)))
				while fbx < x2:
					if fbx >= x1:
						draw_line(Vector2(fbx, base_y - h - 8.0), Vector2(fbx, base_y - h - 58.0), Color(0.28 * dim, 0.22 * dim, 0.16 * dim), 2.0)
						draw_colored_polygon(PackedVector2Array([Vector2(fbx, base_y - h - 56.0), Vector2(fbx + 26.0, base_y - h - 50.0), Vector2(fbx, base_y - h - 40.0)]), Color(0.84 * dim, 0.24 * dim, 0.20 * dim))
					fbx += float(cw.get("banner_every_px", 460.0))
	# ----- 좌·우 경계 탑 (성벽이 둘러싸는 인상) -----
	if tb.x > view_l - 90.0 and tb.x < view_r + 90.0:
		_draw_territory_tower(tb.x, int(st["left_tier"]), -1, dim)
	if tb.y > view_l - 90.0 and tb.y < view_r + 90.0:
		_draw_territory_tower(tb.y, int(st["right_tier"]), 1, dim)


func _draw_god_rays(view_l: float, view_w: float, cam_x: float) -> void:
	# 나뭇잎 사이로 쏟아지는 빛줄기
	var a_phase := 0.05 if phase == Phase.DAY else (0.075 if phase == Phase.DUSK_WARNING else 0.065)
	for i in range(5):
		var bx := fmod(cam_x * 0.42 + float(i) * 420.0, 1820.0) + view_l - 260.0
		var sway := sin(anim_time * 0.35 + float(i) * 1.3) * 24.0
		var w := 44.0 + float((i * 29) % 46)
		var col := Color(1.0, 0.90, 0.62, a_phase * (0.7 + 0.3 * sin(anim_time * 0.7 + float(i))))
		if phase == Phase.DUSK_WARNING:
			col = Color(1.0, 0.70, 0.42, a_phase)
		elif phase == Phase.DAWN_SUMMARY:
			col = Color(1.0, 0.82, 0.72, a_phase)
		draw_colored_polygon(PackedVector2Array([
			Vector2(bx, -220.0), Vector2(bx + w, -220.0),
			Vector2(bx + w + 190.0 + sway, ground_y + 8.0), Vector2(bx + 130.0 + sway, ground_y + 8.0),
		]), col)
		draw_circle(Vector2(bx + w * 0.5, 40.0), w * 0.9, Color(1.0, 0.92, 0.68, a_phase * 0.5))


func _draw_hunting_grounds_and_camps() -> void:
	var gy := ground_y
	for i in range(hunting_grounds.size()):
		var hg: Dictionary = hunting_grounds[i]
		var hx := float(hg["x"])
		var hr := float(hg["radius"])
		var cap := get_hunting_ground_capacity(i)
		var max_cap := int(hg.get("max_wildlife", 2))
		# 들판 풀밭·꽃 패치 (수용량이 줄면 마름)
		var meadow_col := Color(0.40, 0.56, 0.30) if cap > 0 else Color(0.46, 0.42, 0.30)
		for k in range(7):
			var fx := hx + float(k - 3) * hr * 0.24 + float((k * 37) % 19) - 9.0
			draw_rect(Rect2(fx - 14.0, gy - 3.0, 28.0, 4.0), meadow_col)
			if cap > 0 and k % 2 == 0:
				draw_rect(Rect2(fx, gy - 8.0, 2.0, 5.0), meadow_col.lightened(0.10))
				draw_rect(Rect2(fx - 2.0, gy - 10.0, 5.0, 3.0), Color(0.96, 0.84, 0.52))
		# 사냥터 팻말 (들판 가장자리)
		var sign_x := hx - hr * 0.92
		draw_rect(Rect2(sign_x - 2.0, gy - 44.0, 4.0, 44.0), Color(0.36, 0.26, 0.16))
		draw_rect(Rect2(sign_x - 32.0, gy - 62.0, 64.0, 20.0), Color(0.56, 0.42, 0.24))
		draw_rect(Rect2(sign_x - 32.0, gy - 62.0, 64.0, 3.0), Color(0.70, 0.52, 0.30))
		_draw_nameplate(sign_x, gy - 70.0, "%s 사냥터" % str(hg.get("name", "들판")), Color(0.84, 1.0, 0.72))
		# 수용량 표시 (작은 잎사귀 핍)
		for k in range(max_cap):
			var px := sign_x - 14.0 + float(k) * 14.0
			var leaf_col := Color(0.60, 0.92, 0.42) if k < cap else Color(0.42, 0.36, 0.30)
			draw_rect(Rect2(px - 4.0, gy - 86.0, 8.0, 5.0), leaf_col)
			draw_rect(Rect2(px - 1.0, gy - 89.0, 2.0, 4.0), leaf_col.lightened(0.14))
		# 방랑자 캠프
		var cx := float(hg["camp_x"])
		var displaced := is_camp_displaced(i)
		if displaced:
			draw_rect(Rect2(cx - 22.0, gy - 6.0, 12.0, 6.0), Color(0.40, 0.32, 0.22))
			draw_rect(Rect2(cx + 6.0, gy - 8.0, 4.0, 8.0), Color(0.34, 0.28, 0.20))
			draw_rect(Rect2(cx + 14.0, gy - 5.0, 10.0, 5.0), Color(0.36, 0.30, 0.22))
			_draw_nameplate(cx, gy - 26.0, "캠프 자리(막힘)", Color(0.74, 0.68, 0.62))
		else:
			draw_rect(Rect2(cx - 22.0, gy - 30.0, 4.0, 30.0), Color(0.40, 0.28, 0.16))
			draw_rect(Rect2(cx + 18.0, gy - 30.0, 4.0, 30.0), Color(0.40, 0.28, 0.16))
			draw_colored_polygon(PackedVector2Array([Vector2(cx - 28.0, gy - 26.0), Vector2(cx, gy - 54.0), Vector2(cx + 28.0, gy - 26.0)]), Color(0.62, 0.52, 0.34))
			draw_colored_polygon(PackedVector2Array([Vector2(cx - 20.0, gy - 27.0), Vector2(cx, gy - 50.0), Vector2(cx + 2.0, gy - 27.0)]), Color(0.30, 0.24, 0.16))
			var fl := sin(anim_time * 9.0 + float(i)) * 2.0
			draw_rect(Rect2(cx + 32.0, gy - 14.0, 12.0, 4.0), Color(0.36, 0.24, 0.14))
			draw_colored_polygon(PackedVector2Array([Vector2(cx + 34.0, gy - 14.0), Vector2(cx + 40.0, gy - 26.0 - fl), Vector2(cx + 46.0, gy - 14.0)]), Color(1.0, 0.56, 0.18))
			_draw_nameplate(cx, gy - 60.0, "방랑자 캠프", Color(0.96, 0.92, 0.80))


func _draw_outposts() -> void:
	var gy := ground_y
	for op in outposts:
		var ox := float(op["x"])
		if bool(op.get("built", false)):
			# 전초 망루: 통나무 발판 + 지붕 + 깃발 + 횃불
			draw_rect(Rect2(ox - 20.0, gy - 6.0, 40.0, 6.0), Color(0.44, 0.36, 0.26))
			draw_rect(Rect2(ox - 16.0, gy - 48.0, 6.0, 42.0), Color(0.46, 0.32, 0.18))
			draw_rect(Rect2(ox + 10.0, gy - 48.0, 6.0, 42.0), Color(0.46, 0.32, 0.18))
			draw_rect(Rect2(ox - 22.0, gy - 56.0, 44.0, 10.0), Color(0.54, 0.38, 0.20))
			draw_rect(Rect2(ox - 22.0, gy - 56.0, 44.0, 3.0), Color(0.66, 0.48, 0.26))
			for r in range(3):
				var rx := ox - 18.0 + float(r) * 14.0
				draw_line(Vector2(rx, gy - 48.0), Vector2(rx, gy - 10.0), Color(0.38, 0.26, 0.14), 2.0)
			draw_rect(Rect2(ox - 28.0, gy - 72.0, 56.0, 8.0), Color(0.20, 0.24, 0.32))
			draw_rect(Rect2(ox - 20.0, gy - 80.0, 40.0, 8.0), Color(0.24, 0.28, 0.36))
			# 깃발 펄턱임
			var fl2 := sin(anim_time * 5.5) * 3.0
			draw_rect(Rect2(ox + 22.0, gy - 112.0, 3.0, 40.0), Color(0.34, 0.26, 0.16))
			draw_colored_polygon(PackedVector2Array([Vector2(ox + 25.0, gy - 110.0), Vector2(ox + 47.0 + fl2, gy - 104.0), Vector2(ox + 25.0, gy - 96.0)]), Color(0.80, 0.26, 0.22))
			draw_rect(Rect2(ox - 2.0, gy - 92.0, 4.0, 14.0), Color(0.30, 0.22, 0.14))
			if phase == Phase.NIGHT or are_torches_lit():
				draw_circle(Vector2(ox, gy - 84.0), 30.0, Color(1.0, 0.64, 0.26, 0.16 + 0.04 * sin(anim_time * 8.0)))
				draw_rect(Rect2(ox - 3.0, gy - 86.0, 6.0, 6.0), Color(1.0, 0.86, 0.44))
			_draw_nameplate(ox, gy - 100.0, "%s(전초)" % str(op["label"]), Color(1.0, 0.90, 0.70))
		else:
			draw_rect(Rect2(ox - 24.0, gy - 8.0, 48.0, 8.0), Color(0.42, 0.36, 0.28))
			draw_rect(Rect2(ox - 2.0, gy - 46.0, 4.0, 38.0), Color(0.36, 0.26, 0.16))
			draw_rect(Rect2(ox - 34.0, gy - 62.0, 68.0, 18.0), Color(0.54, 0.40, 0.24))
			draw_rect(Rect2(ox - 34.0, gy - 62.0, 68.0, 3.0), Color(0.68, 0.50, 0.30))
			_draw_nameplate(ox, gy - 70.0, "%s(%d)" % [str(op["label"]), int(op["cost"])], Color(0.94, 0.88, 0.74))
			if bool(op.get("site_ready", false)):
				# 자재만 준비된 공사 현장 — 목수 작업 대기/진행
				for k in range(4):
					draw_rect(Rect2(ox - 26.0 + float(k) * 15.0, gy - 30.0 - float((k * 7) % 12), 5.0, 28.0 + float((k * 7) % 12)), Color(0.56, 0.42, 0.22))
				draw_line(Vector2(ox - 28.0, gy - 30.0), Vector2(ox + 28.0, gy - 52.0), Color(0.62, 0.48, 0.26), 2.5)
				var op_sec := float(op.get("build_sec", 0.0))
				if op_sec <= 0.0:
					op_sec = _construction_sec("outpost")
				var prog := clampf(float(op.get("build_work", 0.0)) / maxf(0.1, op_sec), 0.0, 1.0)
				draw_rect(Rect2(ox - 24.0, gy - 40.0, 48.0, 5.0), Color(0.12, 0.10, 0.10, 0.8))
				draw_rect(Rect2(ox - 24.0, gy - 40.0, 48.0 * prog, 5.0), Color(0.80, 0.70, 0.40))
				_draw_nameplate(ox, gy - 106.0, "공사 중 %d%% · 목수 필요" % int(prog * 100.0), Color(1.0, 0.86, 0.56))
			elif get_town_tier() < int(op.get("required_town_tier", 2)) or not is_sector_unlocked_at(ox):
				_draw_nameplate(ox, gy - 94.0, "본진 %d단계" % int(op.get("required_town_tier", 2)), Color(0.94, 0.62, 0.56))
			else:
				_draw_cost_pips(ox, gy - 98.0, int(op.get("coins", 0)), int(op["cost"]))


func _draw_companion_site() -> void:
	if companion_site.is_empty():
		return
	var sx := float(companion_site["x"])
	var gy := ground_y
	# 바위굴
	draw_circle(Vector2(sx - 16.0, gy - 12.0), 26.0, Color(0.38, 0.38, 0.40))
	draw_circle(Vector2(sx + 18.0, gy - 10.0), 22.0, Color(0.34, 0.34, 0.36))
	draw_circle(Vector2(sx, gy - 18.0), 24.0, Color(0.44, 0.44, 0.46))
	draw_circle(Vector2(sx + 2.0, gy - 10.0), 12.0, Color(0.08, 0.07, 0.08))
	# 굴 앞 삽살개 (발견 전엔 엿보는 모습)
	var peek := 4.0 if not companion_discovered else 0.0
	draw_rect(Rect2(sx - 8.0, gy - 12.0 + peek, 16.0, 12.0), Color(0.94, 0.88, 0.76))
	draw_rect(Rect2(sx - 8.0, gy - 20.0 + peek, 16.0, 10.0), Color(0.94, 0.88, 0.76))
	draw_rect(Rect2(sx - 10.0, gy - 24.0 + peek, 5.0, 8.0), Color(0.16, 0.14, 0.14))
	draw_rect(Rect2(sx + 5.0, gy - 24.0 + peek, 5.0, 8.0), Color(0.16, 0.14, 0.14))
	draw_rect(Rect2(sx - 4.0, gy - 17.0 + peek, 3.0, 3.0), Color(0.08, 0.07, 0.07))
	draw_rect(Rect2(sx + 2.0, gy - 17.0 + peek, 3.0, 3.0), Color(0.08, 0.07, 0.07))
	if has_sapsal:
		draw_circle(Vector2(sx, gy - 20.0), 34.0, Color(1.0, 0.86, 0.48, 0.12 + 0.03 * sin(anim_time * 4.0)))
	var lbl := str(companion_site["label"])
	if has_sapsal:
		lbl += " (동반자)"
	elif companion_discovered:
		lbl += " (%d/%d)" % [int(companion_site.get("coins", 0)), int(companion_site["cost"])]
	_draw_nameplate(sx, gy - 36.0, lbl, Color(1.0, 0.94, 0.70) if has_sapsal else Color(0.94, 0.90, 0.78))
	if companion_discovered and not has_sapsal:
		_draw_cost_pips(sx, gy - 66.0, int(companion_site.get("coins", 0)), int(companion_site["cost"]))


func _draw_sapsal_companion() -> void:
	if not has_sapsal:
		return
	var dx := king_x - king_facing * 44.0
	var gy := ground_y
	var hop := absf(sin(anim_time * 6.0)) * 2.5 if king_moving else sin(anim_time * 2.0) * 0.8
	var y := gy - hop
	# 삽살개: 크림빛 몸·검은 더룡·말린 꼬리·빩간 목걸이
	draw_rect(Rect2(dx - 11.0, y - 14.0, 22.0, 10.0), Color(0.95, 0.90, 0.78))
	draw_rect(Rect2(dx - 11.0, y - 14.0, 22.0, 3.0), Color(1.0, 0.97, 0.88))
	draw_rect(Rect2(dx - 8.0, y - 4.0, 4.0, 5.0), Color(0.34, 0.28, 0.22))
	draw_rect(Rect2(dx + 4.0, y - 4.0, 4.0, 5.0), Color(0.34, 0.28, 0.22))
	var fdir := 1.0 if king_facing >= 0.0 else -1.0
	draw_rect(Rect2(dx + fdir * 9.0 - 4.0, y - 22.0, 12.0, 12.0), Color(0.95, 0.90, 0.78))
	draw_rect(Rect2(dx + fdir * 9.0 - 4.0, y - 24.0, 4.0, 6.0), Color(0.14, 0.12, 0.12))
	draw_rect(Rect2(dx + fdir * 9.0 + 2.0, y - 24.0, 4.0, 6.0), Color(0.14, 0.12, 0.12))
	draw_rect(Rect2(dx + fdir * 12.0 - 2.0, y - 16.0, 3.0, 3.0), Color(0.06, 0.05, 0.05))
	draw_rect(Rect2(dx + fdir * 17.0 - 2.0, y - 13.0, 4.0, 3.0), Color(0.10, 0.08, 0.08))
	draw_rect(Rect2(dx - 6.0, y - 17.0, 12.0, 2.0), Color(0.82, 0.24, 0.20))
	# 꼬리 (살랑)
	var wag := sin(anim_time * 9.0) * 4.0
	draw_rect(Rect2(dx - fdir * 13.0 - 2.0, y - 20.0 + wag * 0.3, 4.0, 8.0), Color(0.95, 0.90, 0.78))
	draw_rect(Rect2(dx - fdir * 16.0 - 2.0, y - 24.0 + wag * 0.5, 4.0, 5.0), Color(0.86, 0.80, 0.68))
	_draw_nameplate(dx, y - 28.0, "삽살개", Color(1.0, 0.94, 0.76))
	# 방향 경고 말풍선
	var warn_txt := ""
	if phase == Phase.DAY or phase == Phase.DUSK_WARNING:
		var plan: Array = get_tonight_wave_plan()
		var l_c := 0
		var r_c := 0
		for e in plan:
			if int(e.get("side", 1)) < 0: l_c += 1
			else: r_c += 1
		if l_c + r_c > 0:
			if l_c > r_c + 1: warn_txt = "◀ 멍!"
			elif r_c > l_c + 1: warn_txt = "멍! ▶"
			else: warn_txt = "◀ 멍 ▶"
	elif phase == Phase.NIGHT:
		var near_e := _find_closest_dokkaebi(king_x, 900.0, true)
		if near_e != -1:
			warn_txt = "◀ 멍!" if float(dokkaebis[near_e]["x"]) < king_x else "멍! ▶"
	if warn_txt != "":
		var bw := 74.0
		draw_rect(Rect2(dx - bw * 0.5, y - 54.0, bw, 20.0), Color(0.10, 0.08, 0.12, 0.85))
		draw_rect(Rect2(dx - bw * 0.5, y - 54.0, bw, 20.0), Color(1.0, 0.86, 0.46, 0.9), false, 1.5)
		draw_string(KOREAN_FONT, Vector2(dx - 27.0, y - 40.0), warn_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1.0, 0.94, 0.72))


func _draw_retreat_guide() -> void:
	if retreat_warning_timer <= 0.0:
		return
	var gy := ground_y
	var pulse := 0.55 + 0.45 * sin(anim_time * 7.0)
	for w in walls:
		var wx := float(w["x"])
		if bool(w.get("collapsed", false)):
			# 무너진 성벽 잔해 + 후퇴선 화살표
			var side := signf(wx)
			for k in range(4):
				var rx := wx + float(k - 2) * 12.0
				draw_rect(Rect2(rx - 5.0, gy - 10.0 - float((k * 7) % 8), 10.0, 6.0), Color(0.42, 0.40, 0.38))
			var ax := wx - side * 70.0
			draw_line(Vector2(wx - side * 20.0, gy - 46.0), Vector2(ax, gy - 46.0), Color(1.0, 0.42, 0.30, 0.55 + 0.35 * pulse), 4.0)
			var tip_x := ax
			draw_colored_polygon(PackedVector2Array([Vector2(tip_x, gy - 46.0), Vector2(tip_x + side * 16.0, gy - 54.0), Vector2(tip_x + side * 16.0, gy - 38.0)]), Color(1.0, 0.46, 0.32, 0.85))
			_draw_nameplate(wx - side * 40.0, gy - 66.0, "후퇴선 → 본진", Color(1.0, 0.62, 0.50))
			# 긴급 복구 진행 바
			var need := float(balance.get_value("wall_defense", "emergency_rebuild_sec", 3.0))
			var prog := clampf(float(w.get("emergency_work", 0.0)) / maxf(0.1, need), 0.0, 1.0)
			if prog > 0.0:
				draw_rect(Rect2(wx - 24.0, gy - 30.0, 48.0, 5.0), Color(0.12, 0.10, 0.10, 0.8))
				draw_rect(Rect2(wx - 24.0, gy - 30.0, 48.0 * prog, 5.0), Color(0.62, 0.86, 0.54))
				_draw_nameplate(wx, gy - 38.0, "목수 긴급 수리 %d%%" % int(prog * 100.0), Color(0.80, 1.0, 0.72))


func _draw_ambient_life(season_idx: int, winter: bool, eve: bool, cam_x: float) -> void:
	if not bool(balance.get_value("background", "ambient_birds", true)):
		return
	# 하늘을 지나가는 새 떼 (낮)
	if phase == Phase.DAY and not winter:
		var n_birds := 3 if not eve else 1
		for i in range(n_birds):
			var bx := cam_x - 700.0 + fmod(anim_time * (22.0 + float(i) * 6.0) + float(i) * 430.0, 1540.0)
			var by := 120.0 + float(i) * 34.0 + sin(anim_time * 1.3 + float(i)) * 12.0
			var flap := sin(anim_time * 9.0 + float(i) * 1.7) * 4.0
			draw_line(Vector2(bx - 8.0, by - flap), Vector2(bx, by), Color(0.20, 0.22, 0.26, 0.75), 2.0)
			draw_line(Vector2(bx, by), Vector2(bx + 8.0, by - flap), Color(0.20, 0.22, 0.26, 0.75), 2.0)
	# 나비·들풀 벌레 (봄·여름·가을)
	if not bool(balance.get_value("background", "ambient_butterflies", true)) or winter or phase == Phase.NIGHT:
		return
	for i in range(8):
		var bfx := cam_x - 640.0 + float((i * 211) % 1280) + sin(anim_time * 0.8 + float(i) * 1.1) * 36.0
		var bfy := ground_y - 24.0 - float((i * 37) % 46) + sin(anim_time * 2.4 + float(i)) * 8.0
		var wing := absf(sin(anim_time * 12.0 + float(i) * 1.3)) * 4.0 + 1.5
		var col := Color(0.98, 0.80, 0.86) if season_idx == 0 else (Color(0.98, 0.96, 0.76) if season_idx == 1 else Color(0.90, 0.62, 0.30))
		draw_rect(Rect2(bfx - wing, bfy - 2.0, wing, 4.0), Color(col.r, col.g, col.b, 0.82))
		draw_rect(Rect2(bfx + 1.0, bfy - 2.0, wing, 4.0), Color(col.r, col.g, col.b, 0.72))
		draw_rect(Rect2(bfx - 1.0, bfy - 2.0, 2.0, 4.0), Color(0.24, 0.20, 0.16, 0.85))


func _draw_fish_jumps() -> void:
	if fish_jumps.is_empty():
		return
	for fj in fish_jumps:
		var prog := clampf(float(fj["age"]) / maxf(0.05, float(fj["life"])), 0.0, 1.0)
		var dir := float(fj.get("dir", 1.0))
		var fx := float(fj["x"]) + dir * prog * 28.0
		var fy := water_y - 4.0 - sin(prog * PI) * 26.0
		if prog < 0.82:
			var face := 1.0 if dir >= 0.0 else -1.0
			draw_rect(Rect2(fx - 7.0, fy - 2.0, 14.0, 4.0), Color(0.76, 0.84, 0.86))
			draw_rect(Rect2(fx - 2.0, fy - 3.0, 6.0, 2.0), Color(0.92, 0.96, 0.98))
			draw_rect(Rect2(fx + face * 7.0 - 2.0, fy - 3.0, 4.0, 5.0), Color(0.62, 0.72, 0.76))
			draw_rect(Rect2(fx + face * 5.0 - 1.0, fy - 1.0, 2.0, 2.0), Color(0.10, 0.12, 0.14))
		# 물보라 방울
		for k in range(4):
			var t0 := maxf(0.0, prog - 0.08 - float(k) * 0.05)
			var sx := float(fj["x"]) + dir * t0 * 28.0 + float(k - 2) * 5.0
			var sy := water_y - 2.0 - sin(t0 * PI) * (10.0 + float(k) * 4.0)
			draw_rect(Rect2(sx, sy, 2.0, 2.0), Color(0.86, 0.96, 0.98, 0.75))
		if prog > 0.82:
			var rr := 8.0 + (prog - 0.82) / 0.18 * 18.0
			draw_arc(Vector2(float(fj["x"]), water_y + 6.0), rr, 0.0, TAU, 16, Color(0.86, 0.96, 1.0, 0.55 * (1.0 - (prog - 0.82) / 0.18)), 2.0)


func _draw_forests() -> void:
	var gy := ground_y
	# ① Sprint 16 (seq 88): 모든 벌목 가능 나무(숲 군락 24 + 분산 16)를 개별 렌더 (Sprint 17: 화면 밖 컬링)
	for t in trees:
		if not _is_in_draw_view(float(t["x"]), 180.0):
			continue
		_draw_tree(t, gy)
	# ② 숲(군락) 표식·팻말 — 캠프/보부상 트레이드오프 정보
	for f in forests:
		var fx := float(f["x"])
		if not _is_in_draw_view(fx, 420.0):
			continue
		var rad := float(f["radius"])
		var trees_left := int(f.get("trees_left", 0))
		var total := maxi(1, int(f.get("trees", 6)))
		var gone := bool(f.get("gone", false))
		if not gone:
			draw_rect(Rect2(fx - rad * 0.9, gy - 2.0, rad * 1.8, 4.0), Color(0.16, 0.24, 0.16, 0.55))
		var sx := float(f.get("sign_x", fx))
		draw_rect(Rect2(sx - 2.0, gy - 48.0, 4.0, 48.0), Color(0.36, 0.26, 0.16))
		draw_rect(Rect2(sx - 32.0, gy - 66.0, 64.0, 20.0), Color(0.56, 0.42, 0.24))
		draw_rect(Rect2(sx - 32.0, gy - 66.0, 64.0, 3.0), Color(0.70, 0.52, 0.30))
		var lbl := "%s · 소나무 %d/%d" % [str(f["label"]).substr(0, 4), trees_left, total]
		if gone:
			lbl = "%s · 사라짐" % str(f["label"]).substr(0, 4)
		_draw_nameplate(sx, gy - 74.0, lbl, Color(0.80, 1.0, 0.74) if not gone else Color(0.70, 0.66, 0.62))
		if not gone:
			for k in range(total):
				var px := sx - float(total - 1) * 6.0 + float(k) * 12.0
				draw_rect(Rect2(px - 3.0, gy - 90.0, 6.0, 5.0), Color(0.36, 0.72, 0.36) if k < trees_left else Color(0.36, 0.30, 0.24))
			if int(f.get("cut_orders", 0)) > 0:
				var bw := 40.0
				var cut_t := float(balance.get_value("builder_work", "cut_time_per_tree", 2.0))
				var prog := clampf(float(f.get("cut_work", 0.0)) / maxf(0.1, cut_t), 0.0, 1.0)
				draw_rect(Rect2(sx - bw * 0.5, gy - 104.0, bw, 5.0), Color(0.10, 0.08, 0.08, 0.8))
				draw_rect(Rect2(sx - bw * 0.5, gy - 104.0, bw * prog, 5.0), Color(0.86, 0.64, 0.32))
				_draw_nameplate(sx, gy - 116.0, "벌목 대기 %d · 목수 작업" % int(f["cut_orders"]), Color(1.0, 0.86, 0.58))
		if not gone and trees_left > 0:
			var buf_w := rad * 1.5
			draw_rect(Rect2(fx - buf_w * 0.5, gy + 4.0, buf_w, 2.0), Color(0.56, 0.86, 0.52, 0.30 + 0.08 * sin(anim_time * 2.0)))


func _draw_tree(t: Dictionary, gy: float) -> void:
	var tx := float(t["x"])
	var rad := float(t.get("radius", 68.0))
	var alive := bool(t.get("alive", true))
	if not alive:
		# 벌목된 그루터기 — 감속 범위 없음. 밝은 나이테와 작은 톱자국으로 베인 나무임을 표시
		draw_rect(Rect2(tx - rad, gy + 3.0, rad * 2.0, 1.0), Color(0.40, 0.32, 0.24, 0.18))
		draw_rect(Rect2(tx - 8.0, gy - 9.0, 16.0, 9.0), Color(0.42, 0.32, 0.20))
		draw_rect(Rect2(tx - 8.0, gy - 10.0, 16.0, 3.0), Color(0.78, 0.66, 0.44))
		draw_circle(Vector2(tx, gy - 9.0), 3.0, Color(0.58, 0.45, 0.28))
		draw_rect(Rect2(tx - 1.0, gy - 22.0, 2.0, 12.0), Color(0.52, 0.42, 0.28))
		draw_rect(Rect2(tx - 5.0, gy - 25.0, 10.0, 5.0), Color(0.66, 0.66, 0.70))
		return
	# 도깨비가 감속 범위 안을 지나가면 잎이 더 크게 흔들린다
	var rustle := 0.0
	for e in dokkaebis:
		if not bool(e.get("flying", false)) and not bool(e.get("bribed", false)) and absf(float(e["x"]) - tx) <= rad:
			rustle = 1.0
			break
	var sway_speed := float(tree_cfg.get("sway_speed", 2.4))
	var sway_amp := float(tree_cfg.get("sway_amp", 3.0)) * (1.0 + rustle * 2.2)
	var ph := float(t.get("phase", 0.0))
	var sway := sin(anim_time * sway_speed + ph) * sway_amp
	var sway2 := sin(anim_time * sway_speed * 1.7 + ph + 0.8) * sway_amp * 1.4
	var hm := float(t.get("height_mult", 1.0))
	var th := 84.0 * hm
	# 감속 범위 표시(지면 옅은 초록선) — 살아 있는 나무만
	draw_rect(Rect2(tx - rad, gy + 3.0, rad * 2.0, 2.0), Color(0.56, 0.86, 0.52, 0.20 + 0.06 * sin(anim_time * 2.0 + ph)))
	# Sprint 18: 굵은 나무 — 더 굵은 줄기·높은 수관·짙은 색
	var thick18 := bool(t.get("thick", false))
	var tw18 := 1.24 if thick18 else 1.0
	var trunk_col := Color(0.30, 0.20, 0.11) if thick18 else Color(0.34, 0.24, 0.14)
	var leaf_a := Color(0.15, 0.37, 0.21) if thick18 else Color(0.18, 0.42, 0.24)
	var leaf_b := Color(0.19, 0.45, 0.25) if thick18 else Color(0.22, 0.50, 0.28)
	var leaf_c := Color(0.25, 0.54, 0.29) if thick18 else Color(0.28, 0.58, 0.32)
	# Sprint 23: 섬별 수종 색감 (더 큰 섬 = 붉은 단풍, 강화도 = 짙은 소나무, 한양 = 메마른 회갈색)
	var gl_v: Variant = _get_region().get("ground", {})
	if gl_v is Dictionary and (gl_v as Dictionary).get("tree_leaf", null) is Array:
		var tl: Array = (gl_v as Dictionary)["tree_leaf"]
		if tl.size() >= 3:
			var leaf_base := Color(float(tl[0]), float(tl[1]), float(tl[2]))
			leaf_a = leaf_base.darkened(0.14)
			leaf_b = leaf_base
			leaf_c = leaf_base.lightened(0.14)
	# 줄기
	draw_rect(Rect2(tx - 4.0 * tw18, gy - 34.0, 8.0 * tw18, 34.0), trunk_col)
	draw_rect(Rect2(tx - 4.0 * tw18, gy - 34.0, 3.0 * tw18, 34.0), trunk_col.darkened(0.28))
	# 수관 3단 — 윗단일수록 흔들림이 크다
	draw_colored_polygon(PackedVector2Array([Vector2(tx - 30.0 * tw18 + sway * 0.35, gy - 28.0), Vector2(tx + sway * 0.5, gy - th), Vector2(tx + 30.0 * tw18 + sway * 0.35, gy - 28.0)]), leaf_a)
	draw_colored_polygon(PackedVector2Array([Vector2(tx - 23.0 * tw18 + sway * 0.75, gy - 46.0), Vector2(tx + sway, gy - th - 12.0), Vector2(tx + 23.0 * tw18 + sway * 0.75, gy - 46.0)]), leaf_b)
	draw_colored_polygon(PackedVector2Array([Vector2(tx - 15.0 * tw18 + sway2, gy - 62.0), Vector2(tx + sway2 * 1.15, gy - th - 22.0), Vector2(tx + 15.0 * tw18 + sway2, gy - 62.0)]), leaf_c)
	draw_rect(Rect2(tx - 8.0 * tw18, gy - 36.0, 16.0 * tw18, 3.0), Color(0.30, 0.20, 0.12))
	if rustle > 0.0:
		# 통과 중 흔들림 표시: 잎이 튀는 작은 점
		var flick := fmod(anim_time * 3.0 + ph, 1.0)
		draw_circle(Vector2(tx - 12.0 + sway2, gy - th - 26.0 - flick * 6.0), 2.0, Color(0.72, 0.96, 0.52, 0.85 * (1.0 - flick * 0.6)))
		draw_circle(Vector2(tx + 14.0 + sway, gy - th - 16.0 - (1.0 - flick) * 6.0), 2.0, Color(0.72, 0.96, 0.52, 0.85 * (0.4 + flick * 0.5)))
	# 분산 나무: 비용 슬롯(주문 엽전) · 벌목 주문 진행 바 + 가까이 있을 때 이름표
	var grp := str(t.get("group", ""))
	if grp == "":
		if int(t.get("cut_orders", 0)) > 0:
			var bw2 := 40.0
			var cut_t2 := float(balance.get_value("builder_work", "cut_time_per_tree", 2.0))
			var prog2 := clampf(float(t.get("cut_work", 0.0)) / maxf(0.1, cut_t2), 0.0, 1.0)
			draw_rect(Rect2(tx - bw2 * 0.5, gy - th - 44.0, bw2, 5.0), Color(0.10, 0.08, 0.08, 0.8))
			draw_rect(Rect2(tx - bw2 * 0.5, gy - th - 44.0, bw2 * prog2, 5.0), Color(0.86, 0.64, 0.32))
			_draw_nameplate(tx, gy - th - 52.0, "벌목 대기 %d · 목수 작업" % int(t.get("cut_orders", 0)), Color(1.0, 0.86, 0.58))
		else:
			var o_cost := int(t.get("order_cost", 1))
			var o_paid := clampi(int(t.get("order_coins", 0)), 0, o_cost)
			if absf(king_x - tx) <= 160.0 or o_paid > 0:
				_draw_cost_pips(tx, gy - th - 22.0, o_paid, o_cost)
			if absf(king_x - tx) <= rad:
				_draw_nameplate(tx, gy - th - 38.0, "%s · 감속 x%.2f · %d닢→%d닢" % [str(t.get("label", "들소나무")), float(t.get("slow_mult", 0.85)), o_cost, int(t.get("yield_coins", 1))], Color(1.0, 0.92, 0.62) if thick18 else Color(0.82, 1.0, 0.78))


func _draw_cleared_lots() -> void:
	# Sprint 18: 벌목 터 — 풀밭이 된 빈 땅. 논 건설 비용 슬롯(3엽전) 또는 공사 진행률 표시
	for lot in cleared_lots:
		var lx := float(lot.get("x", 0.0))
		if not _is_in_draw_view(lx, 140.0):
			continue
		var gy := ground_y
		draw_rect(Rect2(lx - 34.0, gy - 3.0, 68.0, 5.0), Color(0.42, 0.58, 0.28, 0.88))
		for gi in range(6):
			var gx := lx - 28.0 + float(gi) * 11.0 + sin(anim_time * 2.0 + float(gi)) * 1.5
			draw_line(Vector2(gx, gy - 1.0), Vector2(gx + sin(anim_time * 3.0 + float(gi) * 2.0) * 3.0, gy - 11.0), Color(0.42, 0.74, 0.34), 2.0)
		if bool(lot.get("built", false)):
			continue
		var lot_cost := int(balance.get_value("costs", "farm_plot", 3))
		if bool(lot.get("constructing", false)):
			var bsec := float(lot.get("build_sec", 2.5))
			var prog := clampf(float(lot.get("build_work", 0.0)) / maxf(0.1, bsec), 0.0, 1.0)
			draw_rect(Rect2(lx - 28.0, gy - 42.0, 56.0, 7.0), Color(0.08, 0.07, 0.07, 0.85))
			draw_rect(Rect2(lx - 28.0, gy - 42.0, 56.0 * prog, 7.0), Color(0.96, 0.80, 0.34))
			_draw_nameplate(lx, gy - 56.0, "논 공사 %d%% · 목수 %d명" % [int(prog * 100.0), int(lot.get("working_builders", 0))], Color(1.0, 0.92, 0.62))
		else:
			var paid := int(lot.get("coins", 0))
			if absf(king_x - lx) <= 200.0 or paid > 0:
				_draw_cost_pips(lx, gy - 30.0, paid, lot_cost)
			if absf(king_x - lx) <= 110.0:
				_draw_nameplate(lx, gy - 48.0, "벌목 터 · 엽전 %d닢 → 논" % lot_cost, Color(0.86, 0.96, 0.72))


func _draw_merchant() -> void:
	# Sprint 18: 보부상 상시 NPC — 첫 방문 무료 8엽전, 1엽전을 주면 멀리 다녀와 8엽전을 왕 앞에 뿌린다
	if merchant.is_empty():
		return
	var mx := float(merchant.get("x", 150.0))
	if not _is_in_draw_view(mx, 200.0):
		return
	var gy := ground_y
	var t := anim_time + mx * 0.01
	var bob := sin(t * 3.0) * 1.5
	var mode := str(merchant.get("mode", "home"))
	draw_rect(Rect2(mx - 14.0, gy - 3.0, 28.0, 3.0), Color(0.06, 0.05, 0.05, 0.30))
	# 큰 지게·봇짐 (등 뒤)
	draw_rect(Rect2(mx - 22.0, gy - 46.0 + bob, 16.0, 26.0), Color(0.62, 0.44, 0.24))
	draw_rect(Rect2(mx - 22.0, gy - 46.0 + bob, 16.0, 4.0), Color(0.78, 0.58, 0.32))
	draw_rect(Rect2(mx - 15.0, gy - 58.0 + bob, 4.0, 14.0), Color(0.46, 0.32, 0.18))
	# 몸통 (쪽빛 두루마기) + 행수 띠
	draw_rect(Rect2(mx - 8.0, gy - 32.0 + bob, 18.0, 32.0), Color(0.20, 0.34, 0.56))
	draw_rect(Rect2(mx - 8.0, gy - 32.0 + bob, 6.0, 32.0), Color(0.14, 0.24, 0.42))
	draw_rect(Rect2(mx - 2.0, gy - 22.0 + bob, 12.0, 3.0), Color(0.86, 0.72, 0.34))
	# 얼굴 + 붉은 머리띠 + 수염
	draw_rect(Rect2(mx - 4.0, gy - 42.0 + bob, 11.0, 10.0), Color(0.94, 0.80, 0.66))
	draw_rect(Rect2(mx - 5.0, gy - 44.0 + bob, 13.0, 3.0), Color(0.86, 0.30, 0.24))
	draw_rect(Rect2(mx - 1.0, gy - 34.0 + bob, 6.0, 3.0), Color(0.30, 0.26, 0.24))
	draw_rect(Rect2(mx - 6.0, gy - 4.0, 5.0, 4.0), Color(0.24, 0.20, 0.16))
	draw_rect(Rect2(mx + 2.0, gy - 4.0, 5.0, 4.0), Color(0.24, 0.20, 0.16))
	for k in range(2):
		_draw_yeopjeon(Vector2(mx + 11.0 + float(k) * 7.0, gy - 12.0 - float(k) * 5.0), 4.5)
	if mode == "home":
		var gift_done := bool(merchant.get("first_gift_done", false))
		var o_cost := int(balance.get_value("merchant", "advance_cost", 1))
		var o_paid := clampi(int(merchant.get("coins", 0)), 0, o_cost)
		_draw_cost_pips(mx, gy - 68.0, o_paid, o_cost)
		var lbl := "보부상 · 1엽전 → %d엽전" % int(balance.get_value("merchant", "return_coins", 8))
		if not gift_done:
			lbl = "보부상 · 첫 방문 무료 %d엽전" % int(balance.get_value("merchant", "first_gift_coins", 8))
		elif float(merchant.get("timer", 0.0)) > 0.0:
			lbl = "보부상 · 휴식 중 (다음 출발까지 %d초)" % int(ceil(float(merchant.get("timer", 0.0))))
		_draw_nameplate(mx, gy - 86.0, lbl, Color(1.0, 0.94, 0.66))
	elif mode == "away":
		_draw_nameplate(mx, gy - 66.0, "보부상 · 장에 다녀오는 중 %d초" % int(ceil(maxf(0.0, float(merchant.get("timer", 0.0))))), Color(0.86, 0.86, 0.74))
	else:
		_draw_nameplate(mx, gy - 66.0, "보부상 · 돌아오는 중…", Color(1.0, 0.94, 0.66))


func _draw_construction_progress() -> void:
	# Sprint 18: 목수 건축 진행률 바 + 작업 중인 목수 수 표시 (밤 중단 상태 포함)
	for site in _get_construction_sites():
		var key := str(site.get("build_key", ""))
		if key == "cleared_farm":
			continue
		var sx := float(site.get("x", 0.0))
		if not _is_in_draw_view(sx, 160.0):
			continue
		var top := ground_y - 150.0
		if key.begins_with("wall"):
			top = ground_y - 120.0
		elif key.begins_with("tower"):
			top = ground_y - 200.0
		elif key == "farm_plot":
			top = ground_y - 84.0
		elif key.begins_with("fire_cart"):
			top = ground_y - 140.0
		elif key.begins_with("town"):
			top = ground_y - 190.0
		elif key == "outpost":
			top = ground_y - 128.0
		var bsec := float(site.get("build_sec", 0.0))
		if bsec <= 0.0:
			bsec = _construction_sec(key)
		var prog := clampf(float(site.get("build_work", 0.0)) / maxf(0.1, bsec), 0.0, 1.0)
		var wb := int(site.get("working_builders", 0))
		draw_rect(Rect2(sx - 34.0, top, 68.0, 8.0), Color(0.08, 0.07, 0.07, 0.85))
		draw_rect(Rect2(sx - 34.0, top, 68.0 * prog, 8.0), Color(0.96, 0.80, 0.34))
		draw_rect(Rect2(sx - 34.0, top, 68.0, 2.0), Color(0.46, 0.36, 0.16, 0.8))
		for bi in range(maxi(wb, 1)):
			var bx := sx - 16.0 + float(bi) * 16.0 + sin(anim_time * 12.0 + float(bi)) * 3.0
			draw_rect(Rect2(bx - 3.0, top - 10.0 + sin(anim_time * 14.0 + float(bi)) * 2.0, 6.0, 6.0), Color(0.74, 0.60, 0.40))
		var status := ""
		if wb > 0:
			status = "공사 중 %d%% · 목수 %d명" % [int(prog * 100.0), wb]
		elif phase == Phase.NIGHT:
			status = "밤 공사 중단 %d%%" % int(prog * 100.0)
		else:
			status = "목수 대기 %d%%" % int(prog * 100.0)
		_draw_nameplate(sx, top - 20.0, status, Color(1.0, 0.92, 0.62))


func _draw_stamina_spots() -> void:
	var gy := ground_y
	for i in range(stamina_spots.size()):
		var sp: Dictionary = stamina_spots[i]
		var sx := float(sp["x"])
		if not _is_in_draw_view(sx, 240.0):
			continue
		var rad := float(sp.get("radius", 90.0))
		var near := absf(king_x - sx) <= rad
		draw_rect(Rect2(sx - rad * 0.8, gy - 3.0, rad * 1.6, 4.0), Color(0.30, 0.56, 0.40) if near else Color(0.30, 0.48, 0.34))
		for k in range(5):
			var gx := sx - rad * 0.6 + float(k) * rad * 0.3
			draw_rect(Rect2(gx - 1.0, gy - 8.0 - float((k * 5) % 5), 2.0, 8.0), Color(0.46, 0.80, 0.48))
			if str(sp["label"]) == "약수터":
				draw_circle(Vector2(gx, gy - 4.0), 6.0, Color(0.30, 0.70, 0.86, 0.55))
		var pulse := 0.5 + 0.5 * sin(anim_time * 3.0 + float(i))
		if near:
			_draw_interact_pulse(sx, gy - 2.0, 26.0, Color(0.72, 1.0, 0.82))
		else:
			draw_circle(Vector2(sx, gy - 18.0), 8.0 + pulse * 3.0, Color(0.46, 0.96, 0.72, 0.08 + 0.04 * pulse))
		for k in range(4):
			var t := fmod(anim_time * 0.9 + float(k) * 0.25 + float(i) * 0.2, 1.0)
			draw_rect(Rect2(sx - 16.0 + float(k) * 9.0, gy - 14.0 - t * 34.0, 2.0, 2.0), Color(0.72, 1.0, 0.80, (1.0 - t) * 0.85))
		_draw_nameplate(sx, gy - 46.0, "기력 회복 · %s" % str(sp["label"]), Color(0.72, 1.0, 0.84) if near else Color(0.78, 0.92, 0.84))
		if near and mount_stamina < mount_max_stamina:
			_draw_nameplate(sx, gy - 66.0, "+%.0f 기력/초" % float(balance.get_value("stamina", "spot_regen_per_sec", 30.0)), Color(0.86, 1.0, 0.76))


func _draw_seal_alert(cam_x: float) -> void:
	var c := _find_seal_carrier()
	var has_target := false
	var tx := 0.0
	var lbl := ""
	var urgent := false
	if not c.is_empty():
		has_target = true
		tx = float(c["x"])
		lbl = "어보 탈취! %s" % str(c.get("label", "도깨비"))
		urgent = true
	elif royal_seal_dropped:
		has_target = true
		tx = royal_seal_x
		lbl = "어보 낙하!"
	if not has_target:
		return
	var view_l := cam_x - 740.0
	var view_r := cam_x + 740.0
	# Sprint 22: 화면 밖(가장자리 밖)에 있을 때만 가장자리 방향 화살표를 그린다 — 화면 안이면 어보 위치/도깨비 머리 위 표시와 HUD 경고줄로 충분
	var offscreen_left := tx < view_l + 60.0
	var offscreen_right := tx > view_r - 60.0
	if not offscreen_left and not offscreen_right:
		return
	var pulse := 0.65 + 0.35 * sin(anim_time * 9.0)
	var ax := view_l + 54.0 if offscreen_left else view_r - 54.0
	var ay := 340.0
	var col := Color(1.0, 0.34, 0.28, 0.55 + 0.45 * pulse) if (urgent or royal_seal_dropped) else Color(1.0, 0.86, 0.36, 0.55 + 0.45 * pulse)
	var d := -1.0 if offscreen_left else 1.0
	for k in range(3):
		var off := float(k) * 15.0
		var a := (0.30 + 0.55 * pulse) * (1.0 - float(k) * 0.22)
		draw_colored_polygon(PackedVector2Array([
			Vector2(ax + d * off, ay - 13.0), Vector2(ax + d * (off + 18.0), ay), Vector2(ax + d * off, ay + 13.0),
		]), Color(col.r, col.g, col.b, a))
	var dist_txt := "%dpx" % int(absf(tx - king_x))
	var arrow_txt := "◀" if offscreen_left else "▶"
	var extra := " · %.1f초" % get_seal_escape_time_left() if urgent else ""
	var lbl_x := ax + (130.0 if offscreen_left else -130.0)
	_draw_nameplate(lbl_x, ay + 30.0, "%s %s %s%s" % [lbl, arrow_txt, dist_txt, extra], col)


func _draw_float_texts() -> void:
	for ft in float_texts:
		var age := float(ft.get("age", 0.0))
		var life := maxf(0.1, float(ft.get("life", 1.6)))
		var a := clampf(1.0 - age / life, 0.0, 1.0)
		var fy := float(ft.get("y", ground_y - 64.0)) - age * 26.0
		var col: Color = ft.get("color", Color(1, 0.9, 0.6))
		var txt := str(ft.get("text", ""))
		var fs := 19
		var tw := KOREAN_FONT.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		draw_string_outline(KOREAN_FONT, Vector2(float(ft["x"]) - tw * 0.5, fy), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(0.06, 0.05, 0.05, a * 0.9))
		draw_string(KOREAN_FONT, Vector2(float(ft["x"]) - tw * 0.5, fy), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(col.r, col.g, col.b, a))


func _draw_dusk_return_indicator() -> void:
	if phase != Phase.DUSK_WARNING:
		return
	var info := get_dusk_return_info()
	var tx := float(info["x"])
	var dir := -1.0 if tx < king_x else 1.0
	var pulse := 0.6 + 0.4 * sin(anim_time * 7.0)
	var ax := king_x + dir * 76.0
	var ay := ground_y - 96.0
	for k in range(3):
		var off := float(k) * 14.0
		var a := (0.35 + 0.45 * pulse) * (1.0 - float(k) * 0.22)
		draw_colored_polygon(PackedVector2Array([
			Vector2(ax + dir * off, ay - 10.0), Vector2(ax + dir * (off + 14.0), ay), Vector2(ax + dir * off, ay + 10.0),
		]), Color(1.0, 0.86, 0.44, a))
	_draw_nameplate(king_x, ground_y - 122.0, "귀환 %s %dpx" % [str(info["label"]), int(info["dist"])], Color(1.0, 0.88, 0.52))
	var cam_ref := cam.position.x if cam != null else king_x
	if absf(tx - cam_ref) < 900.0:
		draw_arc(Vector2(tx, ground_y - 20.0), 30.0 + pulse * 6.0, 0.0, TAU, 18, Color(1.0, 0.86, 0.44, 0.45 + 0.3 * pulse), 2.5)
		draw_colored_polygon(PackedVector2Array([Vector2(tx, ground_y - 72.0), Vector2(tx - 9.0, ground_y - 88.0), Vector2(tx + 9.0, ground_y - 88.0)]), Color(1.0, 0.86, 0.44, 0.7 + 0.25 * pulse))


func _draw_sprint15_pois() -> void:
	# =========================================================
	# Sprint 15: 보석 상자(옥) · 채석장 · 은둔자 장수 · 석상 (Sprint 17: 화면 밖 컬링)
	# =========================================================
	for ch in jade_chests:
		var cx := float(ch["x"])
		if not _is_in_draw_view(cx, 200.0):
			continue
		var opened := bool(ch.get("opened", false))
		# 받침 돌 + 상자
		draw_rect(Rect2(cx - 28.0, ground_y - 6.0, 56.0, 6.0), Color(0.36, 0.36, 0.40))
		if opened:
			draw_rect(Rect2(cx - 18.0, ground_y - 22.0, 36.0, 16.0), Color(0.42, 0.30, 0.18))
			draw_rect(Rect2(cx - 20.0, ground_y - 34.0, 40.0, 6.0), Color(0.50, 0.36, 0.22))
			_draw_nameplate(cx, ground_y - 42.0, "보석 상자 (개방됨)", Color(0.66, 0.72, 0.70))
		else:
			var glow := 0.55 + 0.35 * sin(anim_time * 3.2 + cx)
			draw_circle(Vector2(cx, ground_y - 30.0), 34.0, Color(0.30, 0.95, 0.66, 0.10 * glow))
			draw_rect(Rect2(cx - 20.0, ground_y - 28.0, 40.0, 22.0), Color(0.52, 0.36, 0.20))
			draw_rect(Rect2(cx - 20.0, ground_y - 34.0, 40.0, 8.0), Color(0.66, 0.48, 0.26))
			draw_rect(Rect2(cx - 4.0, ground_y - 30.0, 8.0, 8.0), Color(0.92, 0.80, 0.34))
			# 상자 위 옥 결정
			draw_colored_polygon(PackedVector2Array([
				Vector2(cx, ground_y - 52.0 - glow * 2.0), Vector2(cx + 8.0, ground_y - 42.0), Vector2(cx, ground_y - 34.0), Vector2(cx - 8.0, ground_y - 42.0),
			]), Color(0.40, 0.94, 0.70))
			_draw_nameplate(cx, ground_y - 62.0, "보석 상자 (옥 %d)" % int(ch.get("jades", 3)), Color(0.72, 1.0, 0.86))
			_draw_cost_pips(cx, ground_y - 92.0, int(ch.get("coins", 0)), int(ch.get("cost", 2)))

	if not quarry.is_empty() and _is_in_draw_view(float(quarry["x"]), 220.0):
		var qx := float(quarry["x"])
		var q_open := bool(quarry.get("opened", false))
		# 바위 산 + 곡괭이
		draw_colored_polygon(PackedVector2Array([
			Vector2(qx - 46.0, ground_y), Vector2(qx - 28.0, ground_y - 40.0), Vector2(qx - 4.0, ground_y - 62.0),
			Vector2(qx + 22.0, ground_y - 44.0), Vector2(qx + 40.0, ground_y),
		]), Color(0.46, 0.46, 0.50) if q_open else Color(0.40, 0.38, 0.36))
		draw_colored_polygon(PackedVector2Array([
			Vector2(qx - 22.0, ground_y), Vector2(qx - 6.0, ground_y - 34.0), Vector2(qx + 10.0, ground_y - 22.0), Vector2(qx + 20.0, ground_y),
		]), Color(0.60, 0.60, 0.64) if q_open else Color(0.50, 0.46, 0.42))
		draw_rect(Rect2(qx + 26.0, ground_y - 46.0, 4.0, 46.0), Color(0.44, 0.30, 0.16))
		draw_rect(Rect2(qx + 14.0, ground_y - 50.0, 26.0, 6.0), Color(0.62, 0.64, 0.68))
		if q_open:
			draw_circle(Vector2(qx - 2.0, ground_y - 24.0), 20.0, Color(0.72, 0.86, 1.0, 0.10))
			_draw_nameplate(qx, ground_y - 68.0, "채석장 (석재 기술 해금)", Color(0.82, 0.92, 1.0))
		else:
			_draw_nameplate(qx, ground_y - 68.0, "채석장 (%d)" % int(quarry.get("cost", 10)), Color(0.94, 0.90, 0.78))
			_draw_cost_pips(qx, ground_y - 98.0, int(quarry.get("coins", 0)), int(quarry.get("cost", 10)))

	if not hermit.is_empty() and _is_in_draw_view(float(hermit["x"]), 220.0):
		var hx := float(hermit["x"])
		# 작은 암자 + 은둔자
		draw_rect(Rect2(hx - 26.0, ground_y - 46.0, 52.0, 46.0), Color(0.40, 0.36, 0.30))
		draw_colored_polygon(PackedVector2Array([
			Vector2(hx - 36.0, ground_y - 46.0), Vector2(hx, ground_y - 74.0), Vector2(hx + 36.0, ground_y - 46.0),
		]), Color(0.24, 0.26, 0.30))
		if hermit_unlocked:
			draw_circle(Vector2(hx, ground_y - 26.0), 26.0, Color(0.98, 0.86, 0.42, 0.14))
			_draw_nameplate(hx, ground_y - 80.0, "은둔자 장수 (각성)", Color(1.0, 0.94, 0.66))
		else:
			# 지팡이 든 은둔자 실루엣
			draw_rect(Rect2(hx - 8.0, ground_y - 34.0, 16.0, 26.0), Color(0.56, 0.58, 0.62))
			draw_rect(Rect2(hx - 6.0, ground_y - 42.0, 12.0, 9.0), Color(0.88, 0.80, 0.70))
			draw_rect(Rect2(hx + 12.0, ground_y - 40.0, 3.0, 40.0), Color(0.54, 0.40, 0.24))
			_draw_nameplate(hx, ground_y - 80.0, "은둔자 장수 (옥 %d)" % int(hermit.get("cost", 3)), Color(0.92, 0.92, 1.0))

	for stq in stone_statues:
		var sx := float(stq["x"])
		if not _is_in_draw_view(sx, 200.0):
			continue
		var s_open := bool(stq.get("opened", false))
		draw_rect(Rect2(sx - 18.0, ground_y - 12.0, 36.0, 12.0), Color(0.50, 0.50, 0.54))
		draw_rect(Rect2(sx - 12.0, ground_y - 44.0, 24.0, 32.0), Color(0.62, 0.64, 0.68) if s_open else Color(0.52, 0.52, 0.54))
		draw_rect(Rect2(sx - 9.0, ground_y - 58.0, 18.0, 14.0), Color(0.68, 0.70, 0.74) if s_open else Color(0.56, 0.56, 0.58))
		if s_open:
			draw_circle(Vector2(sx, ground_y - 36.0), 30.0, Color(0.56, 0.95, 0.72, 0.12))
			_draw_nameplate(sx, ground_y - 66.0, str(stq["label"]) + " (봉헌)", Color(0.74, 1.0, 0.84))
		else:
			_draw_nameplate(sx, ground_y - 66.0, "%s (옥 %d)" % [str(stq["label"]), int(stq.get("cost", 2))], Color(0.90, 0.92, 0.96))


func _draw_island_features() -> void:
	# Sprint 24: 섬마다 하나씩 있는 보장 옥 획득처 + 섬 고유 이벤트 2곳
	if not island_jade_site.is_empty():
		var jx := float(island_jade_site["x"])
		if _is_in_draw_view(jx, 200.0):
			var jkind := str(island_jade_site.get("kind", "sealed_chest"))
			var jopened := bool(island_jade_site.get("opened", false))
			var glow := 0.55 + 0.35 * sin(anim_time * 3.0 + jx)
			draw_rect(Rect2(jx - 26.0, ground_y - 5.0, 52.0, 5.0), Color(0.36, 0.36, 0.40))
			match jkind:
				"sealed_chest":
					draw_circle(Vector2(jx, ground_y - 30.0), 32.0, Color(0.30, 0.95, 0.66, 0.09 * glow))
					draw_rect(Rect2(jx - 20.0, ground_y - 26.0, 40.0, 20.0), Color(0.46, 0.32, 0.20))
					draw_rect(Rect2(jx - 20.0, ground_y - 32.0, 40.0, 8.0), Color(0.60, 0.44, 0.26))
					draw_rect(Rect2(jx - 20.0, ground_y - 22.0, 40.0, 3.0), Color(0.90, 0.74, 0.30) if not jopened else Color(0.40, 0.34, 0.26))
					draw_circle(Vector2(jx, ground_y - 20.0), 5.0, Color(0.92, 0.12, 0.12, 0.9) if not jopened else Color(0.3, 0.3, 0.3))
					if not jopened:
						draw_colored_polygon(PackedVector2Array([Vector2(jx, ground_y - 50.0 - glow * 2.0), Vector2(jx + 7.0, ground_y - 40.0), Vector2(jx, ground_y - 33.0), Vector2(jx - 7.0, ground_y - 40.0)]), Color(0.40, 0.94, 0.70))
				"gem_rock":
					draw_circle(Vector2(jx, ground_y - 28.0), 34.0, Color(0.30, 0.95, 0.66, 0.10 * glow))
					draw_colored_polygon(PackedVector2Array([Vector2(jx - 34.0, ground_y), Vector2(jx - 24.0, ground_y - 34.0), Vector2(jx - 4.0, ground_y - 48.0), Vector2(jx + 22.0, ground_y - 32.0), Vector2(jx + 34.0, ground_y)]), Color(0.42, 0.42, 0.46))
					draw_colored_polygon(PackedVector2Array([Vector2(jx - 12.0, ground_y), Vector2(jx - 6.0, ground_y - 26.0), Vector2(jx + 8.0, ground_y - 18.0), Vector2(jx + 12.0, ground_y)]), Color(0.54, 0.54, 0.58))
					if not jopened:
						draw_colored_polygon(PackedVector2Array([Vector2(jx - 4.0, ground_y - 44.0), Vector2(jx + 4.0, ground_y - 36.0), Vector2(jx - 4.0, ground_y - 28.0), Vector2(jx - 12.0, ground_y - 36.0)]), Color(0.36, 0.94, 0.70, 0.75 + 0.2 * glow))
						draw_colored_polygon(PackedVector2Array([Vector2(jx + 14.0, ground_y - 30.0), Vector2(jx + 20.0, ground_y - 24.0), Vector2(jx + 14.0, ground_y - 18.0), Vector2(jx + 8.0, ground_y - 24.0)]), Color(0.40, 0.90, 0.72, 0.75 + 0.2 * glow))
				"tidal_relic":
					draw_circle(Vector2(jx, ground_y - 20.0), 32.0, Color(0.30, 0.90, 0.80, 0.10 * glow))
					draw_rect(Rect2(jx - 30.0, ground_y - 12.0, 60.0, 12.0), Color(0.32, 0.34, 0.30))
					draw_colored_polygon(PackedVector2Array([Vector2(jx - 16.0, ground_y - 8.0), Vector2(jx - 8.0, ground_y - 32.0), Vector2(jx + 12.0, ground_y - 36.0), Vector2(jx + 18.0, ground_y - 10.0)]), Color(0.56, 0.54, 0.46))
					draw_rect(Rect2(jx - 8.0, ground_y - 26.0, 16.0, 4.0), Color(0.76, 0.64, 0.40))
					if not jopened:
						draw_colored_polygon(PackedVector2Array([Vector2(jx + 2.0, ground_y - 36.0 - glow), Vector2(jx + 7.0, ground_y - 30.0), Vector2(jx + 2.0, ground_y - 24.0), Vector2(jx - 3.0, ground_y - 30.0)]), Color(0.42, 0.94, 0.76))
				_:  # palace_report
					draw_circle(Vector2(jx, ground_y - 30.0), 32.0, Color(0.42, 0.86, 0.96, 0.10 * glow))
					draw_rect(Rect2(jx - 22.0, ground_y - 30.0, 44.0, 30.0), Color(0.42, 0.40, 0.42))
					draw_colored_polygon(PackedVector2Array([Vector2(jx - 30.0, ground_y - 30.0), Vector2(jx, ground_y - 50.0), Vector2(jx + 30.0, ground_y - 30.0)]), Color(0.20, 0.32, 0.44))
					draw_rect(Rect2(jx - 8.0, ground_y - 22.0, 16.0, 22.0), Color(0.16, 0.14, 0.14))
					if not jopened:
						draw_rect(Rect2(jx - 4.0, ground_y - 40.0, 8.0, 10.0), Color(0.92, 0.86, 0.62))
						draw_circle(Vector2(jx, ground_y - 44.0), 4.0, Color(0.42, 0.94, 0.76, 0.9))
			if jopened:
				_draw_nameplate(jx, ground_y - 56.0, "%s (개방됨)" % str(island_jade_site["label"]), Color(0.66, 0.74, 0.70))
			else:
				_draw_nameplate(jx, ground_y - 56.0, "%s (옥 %d · 보장)" % [str(island_jade_site["label"]), int(island_jade_site.get("jades", 2))], Color(0.72, 1.0, 0.88))
				_draw_cost_pips(jx, ground_y - 86.0, int(island_jade_site.get("coins", 0)), maxi(1, int(island_jade_site.get("cost", 2))))

	for iev in island_events:
		var ix := float(iev["x"])
		if not _is_in_draw_view(ix, 180.0):
			continue
		var idone := bool(iev.get("completed", false))
		var ikind := str(iev.get("kind", "exile_story"))
		if idone:
			draw_rect(Rect2(ix - 14.0, ground_y - 6.0, 28.0, 6.0), Color(0.48, 0.48, 0.48))
			_draw_nameplate(ix, ground_y - 20.0, "%s (완료)" % str(iev.get("label", "")), Color(0.68, 0.72, 0.68))
			continue
		var iglow := 0.6 + 0.3 * sin(anim_time * 3.4 + ix)
		match ikind:
			"exile_story", "ferry_map", "palace_scroll":
				draw_rect(Rect2(ix - 3.0, ground_y - 46.0, 6.0, 46.0), Color(0.46, 0.32, 0.18))
				draw_rect(Rect2(ix - 16.0, ground_y - 44.0, 32.0, 5.0), Color(0.58, 0.42, 0.24))
				draw_rect(Rect2(ix - 11.0, ground_y - 38.0, 22.0, 18.0), Color(0.94, 0.88, 0.68))
				draw_rect(Rect2(ix - 11.0, ground_y - 38.0, 22.0, 3.0), Color(0.80, 0.64, 0.30))
				draw_rect(Rect2(ix - 6.0, ground_y - 31.0, 12.0, 2.0), Color(0.38, 0.32, 0.24))
				draw_rect(Rect2(ix - 6.0, ground_y - 26.0, 8.0, 2.0), Color(0.38, 0.32, 0.24))
				draw_circle(Vector2(ix - 18.0, ground_y - 48.0 + sin(anim_time * 3.0) * 2.0), 3.5, Color(1.0, 0.92, 0.52, 0.6 + 0.3 * iglow))
			"driftwood_cache":
				draw_rect(Rect2(ix - 26.0, ground_y - 14.0, 52.0, 6.0), Color(0.52, 0.38, 0.22))
				draw_rect(Rect2(ix - 22.0, ground_y - 22.0, 46.0, 6.0), Color(0.60, 0.44, 0.26))
				draw_rect(Rect2(ix - 16.0, ground_y - 30.0, 34.0, 6.0), Color(0.48, 0.34, 0.20))
				draw_circle(Vector2(ix - 18.0, ground_y - 16.0), 6.0, Color(0.66, 0.50, 0.30))
				draw_circle(Vector2(ix - 10.0, ground_y - 24.0), 5.0, Color(0.58, 0.42, 0.26))
			"maple_harvest":
				draw_rect(Rect2(ix - 2.0, ground_y - 16.0, 4.0, 16.0), Color(0.40, 0.28, 0.16))
				draw_circle(Vector2(ix, ground_y - 26.0), 18.0, Color(0.74, 0.30, 0.20))
				draw_circle(Vector2(ix - 12.0, ground_y - 20.0), 11.0, Color(0.84, 0.42, 0.26))
				draw_circle(Vector2(ix + 12.0, ground_y - 21.0), 10.0, Color(0.66, 0.26, 0.18))
				draw_rect(Rect2(ix - 6.0, ground_y - 12.0, 4.0, 8.0), Color(0.46, 0.72, 0.36))
				draw_rect(Rect2(ix + 4.0, ground_y - 12.0, 4.0, 8.0), Color(0.46, 0.72, 0.36))
			"hunter_hideout":
				draw_colored_polygon(PackedVector2Array([Vector2(ix - 26.0, ground_y), Vector2(ix, ground_y - 36.0), Vector2(ix + 26.0, ground_y)]), Color(0.42, 0.34, 0.24))
				draw_rect(Rect2(ix - 6.0, ground_y - 16.0, 12.0, 16.0), Color(0.16, 0.12, 0.10))
				draw_line(Vector2(ix + 10.0, ground_y - 6.0), Vector2(ix + 24.0, ground_y - 34.0), Color(0.62, 0.50, 0.30), 2.0)
			"mudflat_clam":
				draw_rect(Rect2(ix - 26.0, ground_y - 8.0, 52.0, 8.0), Color(0.34, 0.34, 0.28))
				draw_circle(Vector2(ix - 10.0, ground_y - 10.0), 9.0, Color(0.76, 0.72, 0.62))
				draw_circle(Vector2(ix + 10.0, ground_y - 9.0), 8.0, Color(0.66, 0.62, 0.52))
				draw_circle(Vector2(ix, ground_y - 16.0), 7.0, Color(0.84, 0.80, 0.70))
				draw_rect(Rect2(ix - 12.0, ground_y - 13.0, 24.0, 2.0), Color(0.46, 0.44, 0.36))
			"ruined_forge":
				draw_rect(Rect2(ix - 24.0, ground_y - 24.0, 30.0, 24.0), Color(0.34, 0.30, 0.28))
				draw_rect(Rect2(ix - 20.0, ground_y - 20.0, 12.0, 12.0), Color(0.92, 0.46, 0.20, 0.45 + 0.3 * iglow))
				draw_rect(Rect2(ix + 8.0, ground_y - 10.0, 20.0, 10.0), Color(0.30, 0.30, 0.34))
				draw_rect(Rect2(ix + 12.0, ground_y - 16.0, 12.0, 6.0), Color(0.44, 0.42, 0.44))
			_:  # default marker
				draw_colored_polygon(PackedVector2Array([Vector2(ix - 18.0, ground_y), Vector2(ix, ground_y - 30.0), Vector2(ix + 18.0, ground_y)]), Color(0.48, 0.42, 0.34))
		var irw := get_island_event_reward(iev)
		var irparts: Array = []
		if int(irw["coins"]) > 0: irparts.append("엽%d" % int(irw["coins"]))
		if int(irw["jades"]) > 0: irparts.append("옥%d" % int(irw["jades"]))
		if str(irw["story"]) != "": irparts.append("이야기")
		if str(irw["buff"]) != "": irparts.append("사기")
		_draw_nameplate(ix, ground_y - 52.0, str(iev.get("label", "섬 이벤트")), Color(0.96, 0.90, 0.72))
		_draw_cost_pips(ix, ground_y - 80.0, int(iev.get("coins", 0)), maxi(1, int(iev.get("cost", 1))))
		if not irparts.is_empty():
			_draw_nameplate(ix, ground_y - 98.0, "보상: " + "·".join(PackedStringArray(irparts)), Color(0.92, 0.92, 0.66))


func _draw_exploration_events() -> void:
	# Sprint 17: 5배 확장 맵 탐험 이벤트 — 화면 밖 이벤트는 그리기 생략(컬링)
	for ev in exploration_events:
		var ex := float(ev["x"])
		if not _is_in_draw_view(ex, 160.0):
			continue
		var done := bool(ev.get("completed", false))
		var kind := str(ev.get("kind", ""))
		var col_dim := Color(0.52, 0.50, 0.50)
		if done:
			draw_rect(Rect2(ex - 16.0, ground_y - 8.0, 32.0, 8.0), col_dim)
			_draw_nameplate(ex, ground_y - 20.0, "%s (완료)" % str(ev.get("label", "탐험 지점")), Color(0.66, 0.70, 0.66))
			continue
		match kind:
			"jade_chest":
				var glow := 0.5 + 0.3 * sin(anim_time * 3.0 + ex)
				draw_circle(Vector2(ex, ground_y - 24.0), 26.0, Color(0.30, 0.95, 0.66, 0.10 * glow))
				draw_rect(Rect2(ex - 16.0, ground_y - 24.0, 32.0, 18.0), Color(0.46, 0.34, 0.22))
				draw_rect(Rect2(ex - 16.0, ground_y - 30.0, 32.0, 7.0), Color(0.62, 0.48, 0.30))
				draw_colored_polygon(PackedVector2Array([
					Vector2(ex, ground_y - 44.0), Vector2(ex + 6.0, ground_y - 35.0), Vector2(ex, ground_y - 28.0), Vector2(ex - 6.0, ground_y - 35.0),
				]), Color(0.40, 0.94, 0.70))
				_draw_nameplate(ex, ground_y - 54.0, str(ev.get("label", "옥 상자")), Color(0.74, 1.0, 0.86))
			"abandoned_shrine":
				draw_rect(Rect2(ex - 22.0, ground_y - 36.0, 44.0, 36.0), Color(0.42, 0.38, 0.34))
				draw_colored_polygon(PackedVector2Array([
					Vector2(ex - 32.0, ground_y - 36.0), Vector2(ex, ground_y - 62.0), Vector2(ex + 32.0, ground_y - 36.0),
				]), Color(0.28, 0.24, 0.30))
				draw_rect(Rect2(ex - 6.0, ground_y - 26.0, 12.0, 18.0), Color(0.22, 0.20, 0.22))
				_draw_nameplate(ex, ground_y - 70.0, str(ev.get("label", "버려진 신사")), Color(0.92, 0.86, 1.0))
			"resource_node":
				draw_rect(Rect2(ex - 18.0, ground_y - 20.0, 14.0, 20.0), Color(0.52, 0.38, 0.22))
				draw_rect(Rect2(ex + 2.0, ground_y - 16.0, 16.0, 16.0), Color(0.44, 0.32, 0.20))
				draw_rect(Rect2(ex - 20.0, ground_y - 26.0, 40.0, 6.0), Color(0.60, 0.46, 0.28))
				_draw_nameplate(ex, ground_y - 36.0, str(ev.get("label", "자원 노드")), Color(0.94, 0.86, 0.68))
			"npc_help":
				draw_rect(Rect2(ex - 8.0, ground_y - 34.0, 16.0, 34.0), Color(0.50, 0.54, 0.62))
				draw_rect(Rect2(ex - 6.0, ground_y - 44.0, 12.0, 10.0), Color(0.90, 0.80, 0.68))
				draw_rect(Rect2(ex + 10.0, ground_y - 42.0, 3.0, 42.0), Color(0.56, 0.42, 0.24))
				draw_circle(Vector2(ex - 16.0, ground_y - 40.0 + sin(anim_time * 3.0) * 3.0), 4.0, Color(1.0, 0.92, 0.50))
				_draw_nameplate(ex, ground_y - 54.0, str(ev.get("label", "도움 필요한 NPC")), Color(1.0, 0.94, 0.76))
			"peddler_camp":
				draw_colored_polygon(PackedVector2Array([
					Vector2(ex - 26.0, ground_y), Vector2(ex, ground_y - 40.0), Vector2(ex + 26.0, ground_y),
				]), Color(0.60, 0.38, 0.64))
				draw_rect(Rect2(ex - 3.0, ground_y - 18.0, 6.0, 18.0), Color(0.20, 0.16, 0.22))
				draw_rect(Rect2(ex + 12.0, ground_y - 16.0, 12.0, 14.0), Color(0.94, 0.78, 0.28))
				_draw_nameplate(ex, ground_y - 48.0, str(ev.get("label", "보부상 막사")), Color(1.0, 0.84, 1.0))
			"stone_cache":
				# Sprint 24: 돌담/기와 자재 더미 (자재를 엽전으로 환산해 지급)
				draw_colored_polygon(PackedVector2Array([
					Vector2(ex - 24.0, ground_y), Vector2(ex - 16.0, ground_y - 22.0), Vector2(ex + 2.0, ground_y - 28.0), Vector2(ex + 20.0, ground_y - 16.0), Vector2(ex + 26.0, ground_y),
				]), Color(0.50, 0.48, 0.44))
				draw_rect(Rect2(ex - 10.0, ground_y - 18.0, 14.0, 8.0), Color(0.62, 0.60, 0.56))
				draw_rect(Rect2(ex + 6.0, ground_y - 12.0, 12.0, 8.0), Color(0.42, 0.40, 0.38))
				draw_rect(Rect2(ex - 18.0, ground_y - 26.0, 20.0, 4.0), Color(0.56, 0.40, 0.24))
				_draw_nameplate(ex, ground_y - 40.0, str(ev.get("label", "자재 더미")), Color(0.92, 0.86, 0.72))
			"story_cache":
				# Sprint 24: 이야기 조각 — 기둥에 걸린 두루마리
				draw_rect(Rect2(ex - 3.0, ground_y - 44.0, 6.0, 44.0), Color(0.46, 0.32, 0.18))
				draw_rect(Rect2(ex - 14.0, ground_y - 42.0, 28.0, 5.0), Color(0.56, 0.40, 0.22))
				draw_rect(Rect2(ex - 10.0, ground_y - 36.0, 20.0, 16.0), Color(0.92, 0.86, 0.66))
				draw_rect(Rect2(ex - 10.0, ground_y - 36.0, 20.0, 3.0), Color(0.78, 0.62, 0.30))
				draw_rect(Rect2(ex - 6.0, ground_y - 30.0, 12.0, 2.0), Color(0.40, 0.34, 0.26))
				draw_rect(Rect2(ex - 6.0, ground_y - 26.0, 8.0, 2.0), Color(0.40, 0.34, 0.26))
				_draw_nameplate(ex, ground_y - 52.0, str(ev.get("label", "이야기 조각")), Color(0.98, 0.92, 0.72))
			"ambush":
				var triggered := bool(ev.get("triggered", false))
				draw_colored_polygon(PackedVector2Array([
					Vector2(ex - 30.0, ground_y), Vector2(ex - 14.0, ground_y - 28.0), Vector2(ex + 10.0, ground_y - 34.0), Vector2(ex + 30.0, ground_y),
				]), Color(0.24, 0.20, 0.22))
				draw_rect(Rect2(ex - 10.0, ground_y - 18.0, 20.0, 18.0), Color(0.08, 0.06, 0.08))
				if not triggered:
					var eye := 0.55 + 0.45 * sin(anim_time * 4.0 + ex)
					draw_rect(Rect2(ex - 6.0, ground_y - 12.0, 3.0, 3.0), Color(1.0, 0.30, 0.22, 0.5 + 0.5 * eye))
					draw_rect(Rect2(ex + 3.0, ground_y - 12.0, 3.0, 3.0), Color(1.0, 0.30, 0.22, 0.5 + 0.5 * eye))
				_draw_nameplate(ex, ground_y - 44.0, str(ev.get("label", "매복")), Color(1.0, 0.68, 0.62))
		if kind != "ambush":
			_draw_cost_pips(ex, ground_y - 84.0, int(ev.get("coins", 0)), maxi(1, int(ev.get("cost", 0))))
			var rw := get_exploration_event_reward(ev)
			var rparts: Array = []
			if int(rw["coins"]) > 0: rparts.append("엽%d" % int(rw["coins"]))
			if int(rw["jades"]) > 0: rparts.append("옥%d" % int(rw["jades"]))
			if int(rw["wood"]) > 0: rparts.append("목%d" % int(rw["wood"]))
			if int(rw["talisman"]) > 0: rparts.append("부적")
			if str(rw.get("story", "")) != "": rparts.append("이야기")
			if str(rw.get("buff", "")) != "": rparts.append("사기")
			_draw_nameplate(ex, ground_y - 102.0, "보상: " + "·".join(PackedStringArray(rparts)), Color(0.96, 0.90, 0.64))


# =========================================================
# Sprint 23: 거대 도깨비 등장 시각 · 밤 보상 풀 · 섬 차별화 · 궁장 합류 · 히든피스 실효 · 탈것 5종 · 엽전 드롭 제스처
# =========================================================
func _all_mount_site_ids() -> Array:
	return ["bull", "noru", "tiger", "haetae"]


func _scale_region_x(x: float) -> float:
	var sc := float(_get_region().get("poi_scale", 1.0))
	if is_equal_approx(sc, 1.0) or absf(x) <= 6500.0:
		return x
	return signf(x) * (6500.0 + (absf(x) - 6500.0) * sc)


func _apply_region_map_scale() -> void:
	var reg := _get_region()
	var sc := float(reg.get("poi_scale", 1.0))
	for ec in (reg.get("extra_jade_chests", []) as Array):
		if not (ec is Dictionary):
			continue
		jade_chests.append({
			"id": str(ec.get("id", "chest_extra_%d" % jade_chests.size())),
			"label": str(ec.get("label", "보석 상자")),
			"x": float(ec.get("x", 0.0)), "jades": int(ec.get("jades", 2)),
			"cost": int(ec.get("cost", 2)), "coins": 0, "opened": false,
		})
	if not is_equal_approx(sc, 1.0):
		if not island_jade_site.is_empty():
			island_jade_site["x"] = _scale_region_x(float(island_jade_site.get("x", 0.0)))
		for iev in island_events:
			iev["x"] = _scale_region_x(float(iev.get("x", 0.0)))
		# Sprint 29 (28): 랜드마크는 섬 스케일을 따르되(약수터 = 기력 회복 지점과 같은 자리),
		# 큰 귀문(7084) 바로 앞 등대(6525)·보물(6760)은 고정한다 — 2섬(×1.4)에서 보물이 6963까지 밀려 귀문과 121px로 붙던 겹침 해소
		for lm in landmarks:
			if str(lm.get("id", "")) == "lighthouse" or str(lm.get("id", "")) == "treasure":
				continue
			lm["x"] = _scale_region_x(float(lm["x"]))
		for sp in signposts: sp["x"] = _scale_region_x(float(sp["x"]))
		for jc in jade_chests: jc["x"] = _scale_region_x(float(jc["x"]))
		for st in stone_statues: st["x"] = _scale_region_x(float(st["x"]))
		if not hermit.is_empty(): hermit["x"] = _scale_region_x(float(hermit["x"]))
		if not quarry.is_empty(): quarry["x"] = _scale_region_x(float(quarry["x"]))
		if not companion_site.is_empty(): companion_site["x"] = _scale_region_x(float(companion_site["x"]))
		for op in outposts: op["x"] = _scale_region_x(float(op["x"]))
		for f in forests:
			f["x"] = _scale_region_x(float(f["x"]))
			if f.has("sign_x"): f["sign_x"] = _scale_region_x(float(f["sign_x"]))
			if f.has("near_x"): f["near_x"] = _scale_region_x(float(f["near_x"]))
		for t in trees: t["x"] = _scale_region_x(float(t["x"]))
		for sp2 in stamina_spots: sp2["x"] = _scale_region_x(float(sp2["x"]))
		for ev in exploration_events: ev["x"] = _scale_region_x(float(ev["x"]))
		for ms in _mount_sites_runtime: ms["x"] = _scale_region_x(float(ms["x"]))
		for hp in hidden_pieces: hp["x"] = _scale_region_x(float(hp["x"]))
		if not region_landmark.is_empty():
			region_landmark["x"] = _scale_region_x(float(region_landmark.get("x", 0.0)))
		if not general_joined:
			general_join_x = _scale_region_x(general_join_x)
			if not general.is_empty(): general["x"] = general_join_x
	world_min_x = _scale_region_x(base_world_min_x)
	world_max_x = _scale_region_x(base_world_max_x)


func _get_hidden_pieces_cfg() -> Dictionary:
	var v: Variant = balance.data.get("hidden_pieces", {})
	return v if v is Dictionary else {}


func _init_hidden_pieces() -> void:
	hidden_pieces.clear()
	_jangseung_cache_dirty = true
	var hc := _get_hidden_pieces_cfg()
	var br: Array = hc.get("by_region", [])
	var list: Array = (br[region_idx] as Array) if region_idx < br.size() and br[region_idx] is Array else []
	var types: Dictionary = hc.get("types", {}) if hc.get("types", {}) is Dictionary else {}
	for h in list:
		if not (h is Dictionary):
			continue
		var tp := str(h.get("type", "jangseung"))
		var tc: Dictionary = types.get(tp, {}) if types.get(tp, {}) is Dictionary else {}
		hidden_pieces.append({
			"id": str(h.get("id", "hp_%d" % hidden_pieces.size())),
			"type": tp,
			"label": str(tc.get("label", tp)),
			"hint": str(tc.get("hint", "낯선 기운")),
			"effect": str(tc.get("effect", "")),
			"x": float(h.get("x", 0.0)),
			"discover_radius": float(hc.get("discover_radius", 95.0)),
			"hint_radius": float(hc.get("hint_radius", 420.0)),
			"discovered": false,
		})


func _hidden_piece_type_cfg(type_id: String) -> Dictionary:
	var hc := _get_hidden_pieces_cfg()
	var types: Dictionary = hc.get("types", {}) if hc.get("types", {}) is Dictionary else {}
	var v: Variant = types.get(type_id, {})
	return v if v is Dictionary else {}


func get_hidden_piece_by_id(hp_id: String) -> Dictionary:
	for hp in hidden_pieces:
		if str(hp.get("id", "")) == hp_id:
			return hp
	return {}


func get_discovered_hidden_pieces(type_id: String = "") -> Array:
	var out: Array = []
	for hp in hidden_pieces:
		if not bool(hp.get("discovered", false)):
			continue
		if type_id != "" and str(hp.get("type", "")) != type_id:
			continue
		out.append(hp)
	return out


func get_hidden_piece_discovered_count() -> int:
	return get_discovered_hidden_pieces("").size()


func _check_hidden_piece_discoveries() -> void:
	for hp in hidden_pieces:
		if bool(hp.get("discovered", false)):
			continue
		if absf(king_x - float(hp["x"])) <= float(hp.get("discover_radius", 95.0)):
			hp["discovered"] = true
			_jangseung_cache_dirty = true
			add_banner("히든피스 발견 — %s: %s" % [str(hp.get("label", "")), str(hp.get("effect", ""))], 3.5)
			_spawn_particles("spark", float(hp["x"]), 16)
			play_sfx("gong_dawn")
			_autosave("hidden_%s" % str(hp.get("id", "")))


func get_hidden_piece_hint_text() -> String:
	var hc := _get_hidden_pieces_cfg()
	var hr := float(hc.get("hint_radius", 420.0))
	var best := {}
	var best_d := hr
	for hp in hidden_pieces:
		if bool(hp.get("discovered", false)):
			continue
		var d := absf(king_x - float(hp["x"]))
		if d <= best_d:
			best_d = d
			best = hp
	if best.is_empty():
		return ""
	var dir_txt := "←" if float(best["x"]) < king_x else "→"
	return "근처에 히든피스 기운: %s (%s) %s · 가까이 가면 발견" % [str(best.get("hint", "")), str(best.get("label", "")), dir_txt]


func get_hidden_piece_summary_text() -> String:
	var names: Array = []
	for hp in hidden_pieces:
		var mark := "✓" if bool(hp.get("discovered", false)) else "?"
		names.append("%s%s(%s)" % [mark, str(hp.get("label", "")), str(hp.get("effect", ""))])
	return "히든피스 %d/%d — %s" % [get_hidden_piece_discovered_count(), hidden_pieces.size(), " · ".join(PackedStringArray(names))]


func _rebuild_jangseung_cache() -> void:
	# Sprint 30: 발견된 장승만 모아 둔다 (매 호출마다 배열을 새로 만들던 것을 캐시로)
	_jangseung_cache.clear()
	var tc := _hidden_piece_type_cfg("jangseung")
	var rad := float(tc.get("slow_radius", 200.0))
	var mult := float(tc.get("slow_mult", 0.75))
	for hp in hidden_pieces:
		if str(hp.get("type", "")) == "jangseung" and bool(hp.get("discovered", false)):
			_jangseung_cache.append([float(hp["x"]), rad, mult])
	_jangseung_cache_dirty = false


func get_jangseung_slow_mult_at(px: float) -> float:
	if _jangseung_cache_dirty:
		_rebuild_jangseung_cache()
	if _jangseung_cache.is_empty():
		return 1.0
	var m := 1.0
	for j in _jangseung_cache:
		if absf(px - float(j[0])) <= float(j[1]):
			m = minf(m, float(j[2]))
	return m


func _update_jangseung_warning(delta: float) -> void:
	if jangseung_warn_cd > 0.0:
		jangseung_warn_cd = maxf(0.0, jangseung_warn_cd - delta)
	if jangseung_warn_timer > 0.0:
		jangseung_warn_timer = maxf(0.0, jangseung_warn_timer - delta)
		if jangseung_warn_timer <= 0.0:
			jangseung_warn_text = ""
	var jpcs := get_discovered_hidden_pieces("jangseung")
	if jpcs.is_empty():
		return
	var tc := _hidden_piece_type_cfg("jangseung")
	var wr := float(tc.get("warn_radius", 900.0))
	var nearest := -1
	var nearest_d := wr
	for i in range(dokkaebis.size()):
		var e: Dictionary = dokkaebis[i]
		if bool(e.get("flying", false)) or bool(e.get("bribed", false)):
			continue
		if bool(e.get("jangseung_warned", false)):
			continue
		for hp in jpcs:
			var d := absf(float(e["x"]) - float(hp["x"]))
			if d <= nearest_d:
				nearest_d = d
				nearest = i
	if nearest == -1:
		return
	if jangseung_warn_cd > 0.0:
		return
	jangseung_warn_cd = float(tc.get("warn_cooldown_sec", 6.0))
	jangseung_warn_timer = 2.5
	dokkaebis[nearest]["jangseung_warned"] = true
	var e2: Dictionary = dokkaebis[nearest]
	var side_txt := "왼쪽" if float(e2["x"]) < king_x else "오른쪽"
	jangseung_warn_text = "장승 경고! %s %dpx — %s이(가) 다가옵니다" % [side_txt, int(absf(float(e2["x"]) - king_x)), str(e2.get("label", "도깨비"))]
	add_banner("장승이 울립니다 — " + jangseung_warn_text, 2.5)
	play_sfx("alert")


func get_sotdae_respawn_mult() -> float:
	var m := 1.0
	for _hp in get_discovered_hidden_pieces("sotdae"):
		m = minf(m, float(_hidden_piece_type_cfg("sotdae").get("interval_mult", 0.65)))
	return m


func get_sotdae_vagrant_cap_bonus() -> int:
	return get_discovered_hidden_pieces("sotdae").size() * int(_hidden_piece_type_cfg("sotdae").get("cap_bonus", 2))


func get_night_reward_mult() -> float:
	var m := 1.0
	for _hp in get_discovered_hidden_pieces("doltap"):
		m *= float(_hidden_piece_type_cfg("doltap").get("reward_mult", 1.25))
	return m


func get_tool_cost_discount() -> int:
	var d := 0
	for _hp in get_discovered_hidden_pieces("seonangdang"):
		d += int(_hidden_piece_type_cfg("seonangdang").get("tool_discount", 1))
	return d


func get_effective_tool_cost(base_cost: int) -> int:
	return maxi(1, base_cost - get_tool_cost_discount())


func get_brute_spawn_plan(for_day: int = -1) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var d := day if for_day < 0 else for_day
	var counts := get_tonight_wave_counts(d)
	var nb := int(counts.get("brute", 0))
	if nb <= 0:
		return rows
	var bt: Dictionary = balance.get_value("dokkaebi", "brute_timing", {})
	var frac := float(bt.get("night_frac", 0.55))
	var min_eng := float(bt.get("min_engagement_sec", 10.0))
	var tree_avg := float(bt.get("tree_slow_avg", 0.92))
	var min_spawn := float(bt.get("min_spawn_sec", 0.5))
	var use_small := bool(bt.get("use_small_gate_if_alive", true))
	var stagger := float(bt.get("stagger_sec", 0.8))
	var vcfg := get_variant_cfg("brute")
	var spd := get_dokkaebi_speed() * float(vcfg.get("speed_mult", 0.55)) * tree_avg
	var left_share := get_direction_share_left(d)
	var left_n := clampi(_half_up(float(nb) * left_share), 0, nb)
	var side_slots := {-1: 0, 1: 0}
	for i in range(nb):
		var side := -1 if i < left_n else 1
		var gate := "big"
		var gx := left_portal_x if side < 0 else right_portal_x
		if use_small:
			var sg := get_small_gate(side)
			if not sg.is_empty() and not bool(sg.get("destroyed", false)):
				gate = "small"
				gx = float(sg["x"])
		var wall_x := _inner_wall_x_for_side(float(side))
		var dist := absf(gx - wall_x)
		var travel := dist / maxf(1.0, spd)
		var target_t := frac * night_duration
		var max_t := night_duration - travel - min_eng
		var slot := int(side_slots.get(side, 0))
		var spawn_t := minf(target_t + float(slot) * stagger, max_t)
		spawn_t = maxf(min_spawn, spawn_t)
		spawn_t = minf(spawn_t, night_duration)
		side_slots[side] = slot + 1
		var arrive_t := spawn_t + travel
		rows.append({
			"day": d, "side": side, "gate": gate, "gate_x": gx, "wall_x": wall_x,
			"distance": dist, "speed": spd, "travel_sec": travel,
			"spawn_t": spawn_t, "spawn_pct": spawn_t / maxf(0.01, night_duration) * 100.0,
			"arrive_t": arrive_t, "remaining_sec": maxf(0.0, night_duration - arrive_t),
			"meets_min_engagement": (night_duration - arrive_t) >= min_eng - 0.001,
		})
	return rows


func _build_brute_spawn_queue() -> void:
	brute_spawn_queue.clear()
	brute_spawn_index = 0
	if is_region_cleared():
		return
	var rows := get_brute_spawn_plan(day)
	for r in rows:
		brute_spawn_queue.append({"t": float(r["spawn_t"]), "side": int(r["side"]), "gate": str(r["gate"])})


func get_pending_brute_count() -> int:
	return maxi(0, brute_spawn_queue.size() - brute_spawn_index)


func _advance_brute_spawns(night_elapsed: float) -> int:
	var spawned := 0
	while brute_spawn_index < brute_spawn_queue.size() and night_elapsed >= float(brute_spawn_queue[brute_spawn_index].get("t", 0.0)):
		var bq: Dictionary = brute_spawn_queue[brute_spawn_index]
		brute_spawn_index += 1
		_spawn_dokkaebi(int(bq.get("side", 1)), "brute", str(bq.get("gate", "")))
		night_dokkaebi_spawned += 1
		spawned += 1
	return spawned


func _add_night_reward_pool(amount: int) -> void:
	if amount > 0:
		night_reward_pool += amount


func get_night_reward_pool_text() -> String:
	if night_reward_pool <= 0 and phase != Phase.NIGHT:
		return ""
	var mult := get_night_reward_mult()
	var bonus_txt := (" · 돌탑 x%.2f" % mult) if mult > 1.0 else ""
	return "밤 보상 풀: %d닢%s — 마지막 도깨비 처치/밤 끝에 성벽 앞에 한꺼번에 떨어집니다" % [night_reward_pool, bonus_txt]


func _flush_night_reward_pool(reason: String) -> int:
	if night_reward_pool <= 0:
		return 0
	var base := night_reward_pool
	var total := int(round(float(base) * get_night_reward_mult()))
	night_reward_pool = 0
	var ncfg: Dictionary = balance.data.get("night_reward_pool", {}) if balance.data.get("night_reward_pool", {}) is Dictionary else {}
	var off := float(ncfg.get("wall_front_offset", 70.0))
	var l_wall := _inner_wall_x_for_side(-1.0)
	var r_wall := _inner_wall_x_for_side(1.0)
	var lx := l_wall + off
	var rx := r_wall - off
	var half := int(total / 2)
	var rest := total - half
	if bool(ncfg.get("split_sides", true)):
		if half > 0:
			_spawn_coin_burst(half, lx, 54.0, "reward")
		if rest > 0:
			_spawn_coin_burst(rest, rx, 54.0, "reward")
	else:
		_spawn_coin_burst(total, king_x, 60.0, "reward")
	add_banner("밤 보상 풀 %d닢이 성벽 앞에 쏟아집니다! (%s)" % [total, "마지막 도깨비 처치" if reason == "last_kill" else "밤 종료"], 3.2)
	_spawn_particles("coin", lx, 8)
	_spawn_particles("coin", rx, 8)
	play_sfx("coin")
	return total


func _is_last_night_dokkaebi_defeated() -> bool:
	if wave_spawn_queue > 0 or wave_spawn_index < tonight_wave_plan.size():
		return false
	if brute_spawn_index < brute_spawn_queue.size():
		return false
	return _count_wave_dokkaebis() <= 0


func _ensure_archer_shop() -> void:
	for sh in shops:
		if str(sh.get("id", "")) == "shop_bow":
			return
	var layout: Dictionary = balance.data.get("layout", {})
	var shop_cfg: Array = layout.get("shops", [])
	var bx := 1265.0
	for sc in shop_cfg:
		if sc is Dictionary and str(sc.get("id", "")) == "shop_bow":
			bx = float(sc.get("x", 1265.0))
	shops.append({"id": "shop_bow", "label": "활 상점(2)", "x": bx, "job": Job.ARCHER, "cost": int(balance.get_value("costs", "tool_bow", 2)), "stock": 0})
	shops.sort_custom(func(a, b): return float(a["x"]) < float(b["x"]))


func _play_general_encounter(kind: String, at_x: float) -> void:
	# Sprint 31 (36번): 장군 조우 연출 시작 (1.0~2.0초로 제한 — 플레이를 막지 않게 짧게)
	var dur := clampf(float(balance.get_value("general", "encounter_fx_sec", 1.6)), 1.0, 2.0)
	general_encounter_kind = kind
	general_encounter_total = dur
	general_encounter_fx = dur
	general_encounter_x = at_x


func get_general_encounter_fx_state() -> Dictionary:
	# Sprint 31 (36번): 조우 연출 상태 (그리기·테스트 공용)
	if general_encounter_fx <= 0.0 or general_encounter_total <= 0.0:
		return {"active": false, "kind": "", "progress": 0.0, "alpha": 0.0, "duration": 0.0, "x": general_encounter_x}
	var pr := clampf(1.0 - general_encounter_fx / general_encounter_total, 0.0, 1.0)
	return {"active": true, "kind": general_encounter_kind, "progress": pr, "alpha": 1.0 - pr, "duration": general_encounter_total, "x": general_encounter_x}


func _start_general_join_event(gj: Dictionary) -> void:
	general_join_event_active = true
	general_join_announced = true
	var cnt := int(gj.get("ambush_count", 2))
	general_join_enemies = cnt
	var variant := str(gj.get("ambush_variant", "swift"))
	add_banner("장군 발견! 도깨비 무리와 맞서고 있습니다 — 도깨비 %d마리를 물리치면 합류합니다" % cnt, 3.5)
	play_sfx("alert")
	_play_general_encounter("found", general_join_x)
	_spawn_particles("spark", general_join_x, 12)
	for i in range(cnt):
		_spawn_dokkaebi(-1 if i % 2 == 0 else 1, variant, "small")
		var e: Dictionary = dokkaebis[dokkaebis.size() - 1]
		e["x"] = clampf(general_join_x + float(i - (cnt - 1) * 0.5) * 46.0, world_min_x + 40.0, world_max_x - 40.0)
		e["join_guard"] = true
		e["from_gate"] = "join"


func _complete_general_join(gj: Dictionary) -> void:
	general_joined = true
	general_present = true
	general_join_event_active = false
	general_join_enemies = 0
	general["joined"] = true
	general["present"] = true
	general["state"] = GeneralState.FOLLOW_KING
	general["x"] = king_x - king_facing * 56.0
	general["bubble"] = ""
	# Sprint 29 (25): 합류의 실질 효과를 분명히 — 궁장(장수)과 함께 부하 무관 1명이 일행에 합류한다
	var sub_x := clampf(king_x + 46.0 * (1.0 if king_facing >= 0.0 else -1.0), world_min_x + 120.0, world_max_x - 120.0)
	_spawn_unit(Job.OFFICER, sub_x)
	var sub_u: Dictionary = units[units.size() - 1]
	_ensure_officer_stats(sub_u)
	sub_u["officer_mode"] = "idle"
	sub_u["officer_slot_side"] = SLOT_UNASSIGNED
	_add_float_text("장군 합류!", king_x, Color(0.60, 0.96, 1.0))
	_ensure_archer_shop()
	add_banner(str(gj.get("banner", "장군 합류! 장군과 부하 무관 1명이 일행에 합류합니다")), 4.5)
	_spawn_particles("spark", king_x, 26)
	_spawn_particles("spark", general["x"], 14)
	shake_timer = maxf(shake_timer, 0.35)
	play_sfx("win")
	_play_general_encounter("joined", float(general["x"]))
	_autosave("general_join")


func _update_general_join(_delta: float) -> void:
	if general_joined:
		return
	var reg := _get_region()
	var gj: Dictionary = reg.get("general_join", {}) if reg.get("general_join", {}) is Dictionary else {}
	if gj.is_empty():
		return
	if not general_join_event_active:
		if absf(king_x - general_join_x) <= general_join_radius:
			_start_general_join_event(gj)
		return
	var alive := 0
	for e in dokkaebis:
		if bool(e.get("join_guard", false)):
			alive += 1
	general_join_enemies = alive
	if alive <= 0:
		_complete_general_join(gj)


func get_general_join_guide_text() -> String:
	if general_joined:
		return ""
	var reg := _get_region()
	var gj: Dictionary = reg.get("general_join", {}) if reg.get("general_join", {}) is Dictionary else {}
	if gj.is_empty():
		return ""
	if general_join_event_active:
		return "장군이 도깨비 무리와 싸우고 있습니다 — 남은 도깨비 %d마리를 물리치면 합류합니다" % general_join_enemies
	return "%s — 장군이 도깨비와 맞서 버티고 있습니다. 가까이 가면 합류 이벤트가 시작됩니다" % str(gj.get("label", "장군"))


# ---- Sprint 23 draws ----
func _draw_general_code(gx: float) -> void:
	# Sprint 34 이전 코드 드로잉 (캐릭터 시트 로드 실패 시 폴백)
	# Sprint 33 가독성: 접지 그림자 · 외곽선 · 표시 배율 115% · 붉은/청록 두 자락 깃발
	_draw_char_shadow(gx, 13.0 * READ_GENERAL_SCALE, ground_y, 3.4)
	_char_tf_begin(gx, ground_y, READ_GENERAL_SCALE)
	var gen_teal := _read_char_col(Color(0.14, 0.56, 0.66))
	var gen_teal_d := _read_char_col(Color(0.08, 0.36, 0.44))
	var gen_teal_hi := _read_char_col(Color(0.32, 0.80, 0.86))
	var gen_red := _read_char_col(Color(0.86, 0.24, 0.20))
	var gen_gold := _read_char_col(Color(0.98, 0.84, 0.38))
	draw_rect(Rect2(gx - 11.0, ground_y - 44.0, 22.0, 44.0), gen_teal)
	draw_rect(Rect2(gx - 11.0, ground_y - 44.0, 7.0, 44.0), gen_teal_d)
	draw_rect(Rect2(gx + 4.0, ground_y - 42.0, 6.0, 38.0), gen_teal_hi)
	for li in range(3):
		draw_rect(Rect2(gx - 10.0, ground_y - 38.0 + float(li) * 9.0, 20.0, 1.4), Color(0.05, 0.14, 0.18, 0.55))
	draw_rect(Rect2(gx - 13.0, ground_y - 46.0, 6.0, 7.0), gen_teal_d)
	draw_rect(Rect2(gx - 13.0, ground_y - 46.0, 6.0, 2.4), gen_teal_hi)
	draw_rect(Rect2(gx + 7.0, ground_y - 46.0, 6.0, 7.0), gen_teal_d)
	draw_rect(Rect2(gx + 7.0, ground_y - 46.0, 6.0, 2.4), gen_teal_hi)
	draw_rect(Rect2(gx - 7.0, ground_y - 54.0, 14.0, 10.0), _read_char_col(Color(0.96, 0.82, 0.68)))
	draw_rect(Rect2(gx - 10.0, ground_y - 62.0, 20.0, 8.0), _read_char_col(Color(0.14, 0.28, 0.36)))
	draw_rect(Rect2(gx - 10.0, ground_y - 62.0, 20.0, 2.4), _read_char_col(Color(0.44, 0.52, 0.62)))
	draw_rect(Rect2(gx - 2.0, ground_y - 74.0, 4.0, 12.0), gen_red)
	# Sprint 31 (36·39): 금빛 허리띠 + 금빛 흉배
	draw_rect(Rect2(gx - 11.0, ground_y - 30.0, 22.0, 3.0), gen_gold)
	draw_rect(Rect2(gx - 4.0, ground_y - 24.0, 8.0, 7.0), gen_gold)
	draw_rect(Rect2(gx - 2.0, ground_y - 22.0, 4.0, 3.0), _read_char_col(Color(0.24, 0.44, 0.62)))
	# 깃발: 창대 + 어두운 밑선 + 청록 자락 + 붉은 상단 자락 (금빛 테)
	draw_rect(Rect2(gx + 11.0, ground_y - 104.0, 3.0, 94.0), _read_char_col(Color(0.88, 0.80, 0.58)))
	var gflag := sin(anim_time * 5.0) * 3.0
	draw_colored_polygon(PackedVector2Array([Vector2(gx + 13.0, ground_y - 106.0), Vector2(gx + 45.0 + gflag, ground_y - 98.0), Vector2(gx + 38.0 + gflag * 0.6, ground_y - 83.0), Vector2(gx + 13.0, ground_y - 78.0)]), READ_OUTLINE_COL)
	draw_colored_polygon(PackedVector2Array([Vector2(gx + 14.0, ground_y - 103.0), Vector2(gx + 42.0 + gflag, ground_y - 96.0), Vector2(gx + 35.0 + gflag * 0.5, ground_y - 85.0), Vector2(gx + 14.0, ground_y - 80.0)]), gen_teal)
	draw_colored_polygon(PackedVector2Array([Vector2(gx + 14.0, ground_y - 103.0), Vector2(gx + 42.0 + gflag, ground_y - 96.0), Vector2(gx + 38.0 + gflag * 0.75, ground_y - 90.0), Vector2(gx + 14.0, ground_y - 92.0)]), gen_red)
	draw_rect(Rect2(gx + 14.0, ground_y - 103.0, 27.0, 2.2), gen_gold)
	draw_rect(Rect2(gx + 14.0, ground_y - 81.0, 21.0, 2.0), gen_gold)
	_draw_char_rim(gx, ground_y - 74.2, 3.2)
	_draw_char_shoulder_rim(gx, ground_y - 46.0, 13.0, 5.0)
	_draw_scaled_nameplate(gx, ground_y, ground_y - 88.0, str(general["name"]), Color(0.60, 0.96, 1.0))
	_char_tf_end()


func _draw_general_encounter_fx() -> void:
	# Sprint 31 (36번): 장군 조우 연출 — 금빛 확산 고리 · 내려오는 빛줄기 · 흩날리는 금빛 입자 · 이름 강조 (1.6초)
	var fx := get_general_encounter_fx_state()
	if not bool(fx.get("active", false)):
		return
	var gx := float(fx.get("x", 0.0))
	var gy := ground_y
	var pr := float(fx.get("progress", 0.0))
	var al := float(fx.get("alpha", 0.0))
	# 1) 금빛 확산 고리 (두 겹, 시차)
	for k in range(2):
		var p2 := clampf((pr - float(k) * 0.22) / (1.0 - float(k) * 0.22), 0.0, 1.0)
		if p2 <= 0.0 or p2 >= 1.0:
			continue
		draw_arc(Vector2(gx, gy - 40.0), 26.0 + p2 * 74.0, 0.0, TAU, 22, Color(1.0, 0.86, 0.40, (1.0 - p2) * 0.85), 3.0 - float(k))
	# 2) 위에서 내려오는 금빛 빛줄기 3줄
	for k in range(3):
		var off := float(k - 1) * 22.0
		draw_line(Vector2(gx + off * 0.35, gy - 190.0), Vector2(gx + off, gy - 14.0), Color(1.0, 0.88, 0.48, 0.38 * al), 3.0)
	# 3) 흩날리는 금빛 입자 8개
	for k in range(8):
		var ang := float(k) * TAU / 8.0 + 0.4
		var r := 18.0 + pr * 58.0 + float(k % 2) * 10.0
		var px := gx + cos(ang) * r
		var py := gy - 42.0 + sin(ang) * r * 0.72 - pr * 18.0
		draw_rect(Rect2(px - 2.0, py - 2.0, 4.0, 4.0), Color(1.0, 0.90, 0.52, al))
	# 4) 이름 강조 — 금빛 후광 + 강조 이름표
	draw_circle(Vector2(gx, gy - 86.0), 26.0 + 6.0 * sin(pr * PI), Color(1.0, 0.86, 0.40, 0.22 * al))
	var tag := "장군 조우!" if str(fx.get("kind", "")) == "found" else "장군 합류!"
	_draw_nameplate(gx, gy - 108.0 - pr * 8.0, tag, Color(1.0, 0.92, 0.56))


func _draw_general_join_site() -> void:
	if general_join_event_active:
		return
	var reg := _get_region()
	if not (reg.get("general_join", {}) is Dictionary) or (reg.get("general_join", {}) as Dictionary).is_empty():
		return
	var jx := general_join_x
	if not _is_in_draw_view(jx, 220.0):
		return
	var gy := ground_y
	# 임시 막사 + 궁장 실루엣 (고립 상태)
	draw_colored_polygon(PackedVector2Array([Vector2(jx - 34.0, gy), Vector2(jx, gy - 40.0), Vector2(jx + 34.0, gy)]), Color(0.30, 0.34, 0.30))
	draw_rect(Rect2(jx - 22.0, gy - 20.0, 44.0, 20.0), Color(0.22, 0.26, 0.24))
	draw_rect(Rect2(jx - 6.0, gy - 38.0, 12.0, 18.0), Color(0.16, 0.44, 0.50))
	draw_rect(Rect2(jx - 5.0, gy - 48.0, 10.0, 10.0), Color(0.92, 0.78, 0.64))
	draw_rect(Rect2(jx + 10.0, gy - 60.0, 3.0, 42.0), Color(0.70, 0.58, 0.36))
	draw_colored_polygon(PackedVector2Array([Vector2(jx + 13.0, gy - 60.0), Vector2(jx + 34.0, gy - 52.0), Vector2(jx + 13.0, gy - 44.0)]), Color(0.16, 0.62, 0.66, 0.96))
	draw_rect(Rect2(jx + 13.0, gy - 60.0, 21.0, 2.0), Color(0.96, 0.82, 0.38, 0.95))
	draw_circle(Vector2(jx + 20.0, gy - 20.0 + sin(anim_time * 3.0) * 3.0), 4.0, Color(1.0, 0.42, 0.30, 0.8))
	_draw_nameplate(jx, gy - 72.0, "장군 (고립) — 도깨비와 맞서는 중", Color(0.66, 0.96, 1.0))


func _draw_hidden_pieces() -> void:
	var gy := ground_y
	for hp in hidden_pieces:
		var hx := float(hp["x"])
		var disc := bool(hp.get("discovered", false))
		var hint_r := float(hp.get("hint_radius", 420.0))
		if not disc:
			if absf(king_x - hx) > hint_r:
				continue
			# 발견 힌트: 은은한 빛 + '?' 표시
			var a := 0.10 + 0.05 * sin(anim_time * 3.0 + hx)
			draw_circle(Vector2(hx, gy - 24.0), 30.0, Color(0.80, 1.0, 0.86, a))
			_draw_nameplate(hx, gy - 56.0, "? %s — %s" % [str(hp.get("hint", "")), str(hp.get("label", ""))], Color(0.86, 1.0, 0.88, 0.85))
			continue
		if not _is_in_draw_view(hx, 180.0):
			continue
		var tp := str(hp.get("type", ""))
		draw_circle(Vector2(hx, gy - 28.0), 36.0, Color(0.72, 1.0, 0.80, 0.06 + 0.03 * sin(anim_time * 2.4 + hx)))
		if tp == "jangseung":
			# 장승: 나무 기둥 + 얼굴 조각
			draw_rect(Rect2(hx - 9.0, gy - 62.0, 18.0, 62.0), Color(0.52, 0.38, 0.22))
			draw_rect(Rect2(hx - 12.0, gy - 78.0, 24.0, 18.0), Color(0.60, 0.45, 0.26))
			draw_rect(Rect2(hx - 6.0, gy - 72.0, 4.0, 4.0), Color(0.10, 0.08, 0.06))
			draw_rect(Rect2(hx + 2.0, gy - 72.0, 4.0, 4.0), Color(0.10, 0.08, 0.06))
			draw_rect(Rect2(hx - 5.0, gy - 64.0, 10.0, 3.0), Color(0.86, 0.30, 0.24))
			draw_rect(Rect2(hx - 4.0, gy - 5.0, 8.0, 5.0), Color(0.34, 0.24, 0.14))
		elif tp == "sotdae":
			# 솟대: 높은 장대 + 새
			draw_rect(Rect2(hx - 3.0, gy - 96.0, 6.0, 96.0), Color(0.48, 0.34, 0.20))
			draw_rect(Rect2(hx - 16.0, gy - 70.0, 32.0, 4.0), Color(0.44, 0.30, 0.18))
			draw_rect(Rect2(hx - 10.0, gy - 84.0, 20.0, 4.0), Color(0.44, 0.30, 0.18))
			draw_colored_polygon(PackedVector2Array([Vector2(hx - 10.0, gy - 102.0), Vector2(hx + 4.0, gy - 108.0), Vector2(hx + 12.0, gy - 100.0), Vector2(hx - 2.0, gy - 98.0)]), Color(0.92, 0.88, 0.76))
		elif tp == "doltap":
			# 돌탑: 돌 5층
			var cols := [Color(0.50, 0.50, 0.52), Color(0.44, 0.46, 0.48), Color(0.56, 0.54, 0.50)]
			for li in range(5):
				var w := 44.0 - float(li) * 7.0
				draw_rect(Rect2(hx - w * 0.5, gy - float(li + 1) * 12.0, w, 11.0), cols[li % 3])
		elif tp == "seonangdang":
			# 서낭당: 당집 + 오색 천
			draw_rect(Rect2(hx - 22.0, gy - 34.0, 44.0, 34.0), Color(0.56, 0.46, 0.34))
			draw_colored_polygon(PackedVector2Array([Vector2(hx - 30.0, gy - 34.0), Vector2(hx, gy - 56.0), Vector2(hx + 30.0, gy - 34.0)]), Color(0.34, 0.30, 0.28))
			draw_rect(Rect2(hx - 6.0, gy - 26.0, 12.0, 26.0), Color(0.20, 0.16, 0.12))
			for ri in range(3):
				draw_rect(Rect2(hx - 18.0 + float(ri) * 14.0, gy - 44.0 + float(ri) * 2.0, 4.0, 12.0), [Color(0.92, 0.36, 0.30), Color(0.94, 0.80, 0.34), Color(0.36, 0.66, 0.84)][ri])
		_draw_nameplate(hx, gy - 116.0, "%s — %s" % [str(hp.get("label", "")), str(hp.get("effect", ""))], Color(0.76, 1.0, 0.84))


func _draw_region_landmark() -> void:
	if region_landmark.is_empty():
		return
	var lx := float(region_landmark.get("x", 0.0))
	if not _is_in_draw_view(lx, 200.0):
		return
	var gy := ground_y
	var kind := str(region_landmark.get("kind", "stele"))
	if kind == "stele":
		draw_rect(Rect2(lx - 22.0, gy - 12.0, 44.0, 12.0), Color(0.40, 0.40, 0.42))
		draw_rect(Rect2(lx - 14.0, gy - 76.0, 28.0, 64.0), Color(0.52, 0.54, 0.52))
		draw_rect(Rect2(lx - 10.0, gy - 70.0, 20.0, 4.0), Color(0.34, 0.38, 0.34))
		draw_rect(Rect2(lx - 8.0, gy - 56.0, 16.0, 3.0), Color(0.34, 0.38, 0.34))
	elif kind == "maple":
		# 붉은 당산나무: 거대한 단풍 수관 + 신줏단지
		draw_rect(Rect2(lx - 16.0, gy - 96.0, 32.0, 96.0), Color(0.30, 0.20, 0.14))
		draw_circle(Vector2(lx, gy - 118.0), 64.0, Color(0.62, 0.20, 0.14))
		draw_circle(Vector2(lx - 42.0, gy - 102.0), 42.0, Color(0.70, 0.26, 0.16))
		draw_circle(Vector2(lx + 44.0, gy - 104.0), 44.0, Color(0.54, 0.18, 0.12))
		draw_circle(Vector2(lx + 6.0, gy - 150.0), 40.0, Color(0.78, 0.32, 0.18))
		for ri in range(5):
			draw_rect(Rect2(lx - 52.0 + float(ri) * 14.0, gy - 34.0, 4.0, 24.0), Color(0.90, 0.34, 0.26) if ri % 2 == 0 else Color(0.94, 0.80, 0.42))
		draw_rect(Rect2(lx - 12.0, gy - 26.0, 24.0, 18.0), Color(0.44, 0.30, 0.20))
	elif kind == "boat":
		# 강화 돛배 정박지: 돛배 + 닻
		draw_colored_polygon(PackedVector2Array([Vector2(lx - 48.0, gy - 10.0), Vector2(lx + 48.0, gy - 10.0), Vector2(lx + 34.0, gy + 6.0), Vector2(lx - 34.0, gy + 6.0)]), Color(0.38, 0.28, 0.18))
		draw_rect(Rect2(lx - 2.0, gy - 86.0, 4.0, 78.0), Color(0.34, 0.24, 0.14))
		draw_colored_polygon(PackedVector2Array([Vector2(lx + 2.0, gy - 82.0), Vector2(lx + 44.0, gy - 30.0), Vector2(lx + 2.0, gy - 30.0)]), Color(0.88, 0.82, 0.66))
		draw_colored_polygon(PackedVector2Array([Vector2(lx - 2.0, gy - 70.0), Vector2(lx - 32.0, gy - 30.0), Vector2(lx - 2.0, gy - 30.0)]), Color(0.76, 0.72, 0.58))
	else:
		# 궁궐 문: 기와 처마 + 붉은 기둥
		draw_rect(Rect2(lx - 42.0, gy - 72.0, 10.0, 72.0), Color(0.62, 0.20, 0.16))
		draw_rect(Rect2(lx + 32.0, gy - 72.0, 10.0, 72.0), Color(0.62, 0.20, 0.16))
		draw_rect(Rect2(lx - 44.0, gy - 92.0, 88.0, 14.0), Color(0.24, 0.26, 0.32))
		draw_colored_polygon(PackedVector2Array([Vector2(lx - 56.0, gy - 90.0), Vector2(lx - 42.0, gy - 104.0), Vector2(lx + 42.0, gy - 104.0), Vector2(lx + 56.0, gy - 90.0)]), Color(0.28, 0.30, 0.36))
		# Sprint 31 (39번): 궁궐 문 처마 단청 + 금빛 처마 끝 (불탄 한양에서도 남아 있는 단청 자락)
		_draw_dancheong_eave(lx - 40.0, gy - 80.0, 80.0, _s31_static_dim())
		draw_rect(Rect2(lx - 32.0, gy - 58.0, 64.0, 8.0), Color(0.44, 0.30, 0.20))
		draw_rect(Rect2(lx - 30.0, gy - 50.0, 30.0, 50.0), Color(0.30, 0.18, 0.14))
		draw_rect(Rect2(lx + 2.0, gy - 50.0, 30.0, 50.0), Color(0.24, 0.14, 0.12))
	_draw_nameplate(lx, gy - 124.0, "랜드마크 · %s" % str(region_landmark.get("label", "")), Color(1.0, 0.92, 0.68))


func _draw_night_pool_indicator() -> void:
	if night_reward_pool <= 0:
		return
	var off := float(balance.get_value("night_reward_pool", "wall_front_offset", 70.0))
	for side_v in [-1.0, 1.0]:
		var side := float(side_v)
		var wx := _inner_wall_x_for_side(side) - side * off
		var gy := ground_y
		draw_circle(Vector2(wx, gy - 44.0), 30.0, Color(1.0, 0.88, 0.36, 0.12 + 0.05 * sin(anim_time * 4.0)))
		_draw_yeopjeon(Vector2(wx, gy - 44.0), 10.0)
		_draw_nameplate(wx, gy - 66.0, "밤 보상 풀 %d닢" % night_reward_pool, Color(1.0, 0.92, 0.54))


func _draw_drop_gesture() -> void:
	if not (drop_gesture_active or key_drop_held):
		return
	var kx := king_x
	var gy := ground_y
	var bob := sin(anim_time * 9.0) * 4.0
	var ax := kx + 44.0
	for ai in range(3):
		var ay := gy - 86.0 - float(ai) * 14.0 + bob
		draw_rect(Rect2(ax - 3.0, ay, 6.0, 10.0), Color(1.0, 0.90, 0.44, 0.85 - float(ai) * 0.2))
	draw_colored_polygon(PackedVector2Array([Vector2(ax - 11.0, gy - 50.0 + bob), Vector2(ax + 11.0, gy - 50.0 + bob), Vector2(ax, gy - 34.0 + bob)]), Color(1.0, 0.90, 0.44, 0.9))
	_draw_nameplate(kx, gy - 108.0, "↓ 엽전 드롭 중 · 떨어뜨림 %d닢 · 주머니 %d/%d" % [drop_gesture_total, get_pouch_free(), get_pouch_max()], Color(1.0, 0.92, 0.60))


func _draw_mount_passives() -> void:
	if phase == Phase.NIGHT and current_mount == "haetae":
		var r := float(_mount_cfg("haetae").get("night_light_radius", 260.0))
		draw_circle(Vector2(king_x, ground_y - 40.0), r, Color(1.0, 0.86, 0.52, 0.055 + 0.015 * sin(anim_time * 3.0)))
		draw_arc(Vector2(king_x, ground_y - 40.0), r * 0.55, 0.0, TAU, 32, Color(1.0, 0.90, 0.60, 0.18), 2.0)


func debug_join_general() -> void:
	# 테스트/검증용: 섬과 무관하게 궁장 합류 상태로 만든다
	general_joined = true
	general_present = true
	general["joined"] = true
	general["present"] = true
	general["state"] = GeneralState.FOLLOW_KING
	general["x"] = king_x - 40.0
	_ensure_archer_shop()
