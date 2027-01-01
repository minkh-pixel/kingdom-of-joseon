# Sprint 34 — 뮤즈 캐릭터 시트 v1 (character-sheet-v1.webp) 추출·통합

작업 근거: `뮤즈8188 seq 218` 2번 항목 · 기준선 `737e682` (Sprint 34 Fix)
원본: `docs/design-references/character-sheet-v1.webp` (2288×1088, 짙은 남색 배경) — **새로 디자인하지 않고 원화를 그대로 누끼·슬라이스**

## 1. 시트 추출 (원본 → 8종 누끼)
- 배경 제거: 짙은 남색 `rgb(15,17,47)` 기준 색거리(Δ<20) + **발밑 푸른 그림자 규칙**(y≥905, 파랑 우세 `b−max(r,g)≥20`, `r−g≤10`)을 passable 로 두고 **화면 가장자리에서 4-연결 flood fill** → 배경·그림자만 투명. (전역 색 규칙만 쓰면 장군·무관 갑옷과 도깨비 발이 뚫려서, 그림자 규칙은 발밑 띠에만 적용)
- 연결 요소(8-연결) 상위 8개가 정확히 8종과 1:1: prince / peasant / farmer / builder / archer / officer / general / dokkaebi. 무기·깃발·창·활·호미·어깨망치가 각자 같은 성분에 붙어 있어 잘림 없음( officer 창끝 x1388→1626, general 깃발 포함 bbox 350×902 ).
- 발밑 그림자 잔재(그림자 조각이 신발에 붙어 남은 것)는 컷아웃 좌표 기준 수동 확인한 사각형 `CLEAN_RECTS`로 제거(`/workspace/s34sheetwork/prep_cut.py`). 원본 컷아웃: `s34sheetwork/clean_<name>.png`.
- 앵커: 몸통 중심 x(`ANCHOR_X`) · 발밑 기준선 = 컷아웃 최하단(발바닥). 검증 시트 `extracted-8chars-check.png`(위: 전해상도 누끼, 아래: 아틀라스 실사용 픽셀 3×).

## 2. 아틀라스 · 메타데이터
- 리샘플: **프리멀티플라이드 알파 ÁREA 다운스케일**(남색 후광 없음) → RGBA → **512×256 PNG 1장 `assets/chars_v1_sheet/chars_sheet_v1_atlas.png` (93KB)** → Godot **Lossy q0.9 임포트**(`compress/mode=1`, `lossy_quality=0.9`, `.ctex` 30KB). 투명 픽셀 RGB는 인접 불투명 색을 번지게(alpha bleed) 해 빌리니어 샘플링 시 어두운 테두리 방지.
- 표시 높이 계수 `DISP_FACTOR = 0.095` (시트 원본 대비 공통 배율 — 8종 비율 유지), 아틀라스는 표시 크기의 **2배 슈퍼샘플**(dh 51~86 → 아틀라스 102~172px). 8종 모두 1행, 4px 패딩.
- `data/chars_sheet_v1.json`: `sprites.{name} = {rx, ry, rw, rh, ax, by, dh, src_h, src_w}` — `ax` 몸통 중심, `by` 발밑 기준선, `dh` 기본 표시 높이(로컬 px). 아틀라스를 다시 구워 JSON만 바꾸면 인게임 크기가 자동 반영(`_sheet_dh()`).
- `export_presets.cfg` exclude 는 그대로(`docs/*`, `assets/chars/*`[34B 잔여물], `data/chars_v2.json`) — 원본 webp(1.1MB)·취소된 34B 아틀라스는 pck에 0건, 새 경로 `assets/chars_v1_sheet/`·`data/chars_sheet_v1.json`만 포함.

## 3. 인게임 통합 (`scripts/main.gd`)
- 로드: `_load_char_sheet()` — `data/chars_sheet_v1.json` 8종 키 확인 + `load(atlas)` Texture2D. **실패 시 `char_sheet_loaded=false` → 기존 코드 드로잉 함수(`_draw_unit_code`·`_draw_dokkaebi_code`·`_draw_crown_prince_and_mount_code`·`_draw_general_code`)로 폴백**. (기존 함수는 이름만 `_code` 로 남겨 그대로 보존)
- 그리기 헬퍼 `_draw_char_sheet(name, cx, 발밑y, 높이, flip, modulate, rot, off_x, off_y, sx, sy)` — 현재 `_char_tf_begin` 배율 좌표계 안에서 `draw_set_transform`(발밑 anchor 기준 회전·좌우 반전·비균일 스케일) + `draw_texture_rect_region`, 끝나면 기존 변환 복원. 프레임 통계 `sheet_<name>`/`sheet_total` 증가.
- 역할별:
  - **세자**: `_draw_crown_prince_and_mount()` — 기존 탈것(`_draw_mount_sprite`)은 그대로 두고, 그 위에 세자 스프라이트를 발밑을 안장 높이(gy−9)에 얹어 기마 자세로. 횃불·어보·부적 오라·기력 바·속도 핍·지침·드래그 눈금 유지. 피격 시 `hit_flash_timer` 밝기 보정.
  - **백성**: peasant 그대로. **방랑자**: 같은 peasant 스프라이트에 톤 변주(modulate 0.80/0.74/0.62) + 코드 드로잉 **삿갓 소품**(짚색 원뿔·챙·꼭지) 으로 구분.
  - **농민**: farmer(호미 포함) · **목수**: builder(망치·목재 포함) · **활잡이**: archer(갓·활·화살통 포함, 방어선 서쪽 슬롯이면 좌우 반전) · **무관**: officer(세로 창 포함, `facing` 으로 반전, 쓰러짐 자세는 기존 코드 드로잉).
  - **장군**: general 스프라이트에 용 깃발까지 포함 → `_draw_general_sheet()`, 상태(추격 `chase_dir` / 세자 추종 / 약한 성벽 수비)에 따라 방향 반전.
  - **도깨비 1종 스프라이트 + 변형**: 약한(0.83×, 밝은 회보라) · 일반(1×) · 잡귀 swift(0.74×, 연보라) · 거대 brute(1.57×, 붉은 색조, 체력 바) · 날도깨비 flyer(공중 부양 + 기존 박쥐 날개·발광) · 어보도둑 thief(0.98×, 먹빛 modulate + 금빛 복면 띠·어보 자루·0.9초 경고 링) · 뇌물(bribed) 금빛 lerp · 꽝(peddler).
- 동작 연동: 걷기 = 상하 바운스 + 미세 기울기(±0.018rad) · 작업/공격 = 앞뒤 흔들림(목수 망치질 바운스, 농민 호미질 기울기, 활잡이 활 당기기 뒤로 젖힘, 무관 `thrust_timer` 창 찌르기 돌진 + 기울임 + 잔상) · 도깨비 돌진 = 앞으로 기울임 + x 늘이기 + 같은 스프라이트 잔상 3겹 · **피격 = 0.12초 화이트 플래시**(`hit_flash_until`, modulate ×2.35→1.0). 피격 타이머는 `_apply_dokkaebi_damage`·`_dokkaebi_hit_unit`·`_officer_take_hit` 에서 설정.
- 가독성 유지: 접지 그림자(스프라이트 폭에 맞춤) · 림라이트는 스프라이트 머리/관 곡선을 따라 짧은 **윗호**(`_draw_sheet_rim`)로 교체(기존 막대형은 머리 위로 떠 보여서) + 어깨 호 · 밤 `_char_sheet_mod()`(0.86,0.91,1.0)·해질녘·새벽 톤 · 이름표는 `gy − dh − 간격` 으로 머리 위 보정 · 야간 등불 풀/물 반사/중경 안개 그대로.
- `lineup_demo`(개발자 모드): 장군을 `-545` 에 제자리 대기로 추가 → 라인업에서 8종을 한눈에.

## 4. 검증
- 신규 회귀 **S34C-1~5** (누적 **1238/1238 PASS**):
  - S34C-1: 아틀라스 1장(512×256) 로드 · 8종 영역 유효(최소 불투명 0.47) · 모서리 알파 최대 0.00 · 순검정 79px(≈0.1%) · 여백 불투명 0px · 표시높이 40~100
  - S34C-2: Lossy q0.9 임포트 · PNG 93KB · 메타 JSON 8종·시트 출처 · `index.pck` ≤2.5MB
  - S34C-3: 실제 `_draw()` 라인업 프레임에서 8종 드로우콜 8/8 (합계 13, 그림자 24, 림 33, 변환 누수 0)
  - S34C-4: `char_sheet_loaded=false` 폴백 프레임 — 스프라이트 0회, 코드 드로잉 림 29·그림자 24, 복귀 후 13회
  - S34C-5: 피격 화이트 플래시 타이머·modulate 밝아짐·0.12초 뒤 원복, 변형 크기 도깨비 51 < 백성 57 < 장군 86px
- 기존 1233개 단언은 **수정 없이 그대로 PASS** (draw 함수 이름·`READ_*` 상수·`read_frame_stats` 키 유지).
- 성능 `tools/perf_bench.gd` night 100/160 · 3회 (중앙값, `737e682` 교차 측정):
  - night 100: draw_ms 2.168 → **2.252** (+3.9%) · frame_ms 2.845 → 2.921 (+2.7%)
  - night 160: draw_ms 3.128 → **3.032** (−3.1%) · frame_ms 4.271 → **3.955** (−7.4%)
  - after 1회차는 콜드 스파이크(2.70/3.68ms)로 중앙값에서 제외되는 값 그대로 보고.

## 5. 산출물
- 아틀라스: `assets/chars_v1_sheet/chars_sheet_v1_atlas.png`(93KB, 512×256 RGBA) · `data/chars_sheet_v1.json`
- 스크린샷 `/workspace/kingdom-of-joseon-screenshots/sprint34-charsheet-v1/`: `extracted-8chars-check.png`, `after-01~11-*.png`(낮/밤 마을·라인업·서벽·동벽 + 공격/피격 자세 + 도깨비 변형), `mobile-640-lineup-{day,night,strip}.png`, `charsheet-tests-1238pass.txt`, `perf-before/after-rep1~3.*`, `capture34sheet.gd`·`capture_after.log`
- 재현 스크립트: `/workspace/s34sheetwork/{prep_cut.py, build_atlas.py, make_check_sheet.py}`
