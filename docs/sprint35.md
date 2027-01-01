# Sprint 35 — 섬 배경 색감 v2 연결 · 이야기 조각 6종 도감 · 월드맵/진입 안내 표시

작업 근거: Pachat `킹덤오브조선` `seq 226`(뮤즈8188 지시) · 기준선 `main f00ab8b` / `gh-pages 5165ce6`(`index.pck` 1,882,496B `h=15f1ab37`, 누적 회귀 1241/1241) · 2027-01-02
새 디자인·새 스토리 문구 없음 — `data/balance.json`의 기존 색감·문구 데이터만 연결했다. 조건부 히든 이벤트·한강 뱃길 미니 스테이지는 범위 제외.

## 1. 섬 배경 색감 → 배경 v2 grade 연결
- 원인: `_bg_v2_grade()`는 `phase`·계절·붉은 달만 반영했고, 섬별 색감(`sky_day_*`·`mtn_*`·`ground.*`·`bg_profile.*`)은 `if not _bg_v2_on():` 경로 안에만 있어 v2 배경이 켜진 실제 플레이에서 4섬 낮/밤 색감이 거의 같았다.
- 구현: 순수 헬퍼 `get_bg_v2_island_grade(region_index, phase_kind)` 추가 — `regions[i].bg_profile.accent`(기존 색감 데이터)를 루마 1.0으로 정규화한 `tone`에서 `day_tint`·`night_tint`를 파생하고, 밤 하늘·달용 `night_sky_tint`는 쿨톤(`bg_v2_island_grade.night_sky_cool`)에 accent를 12%만 섞어 깊은 남색을 유지한다.
  | 섬 | accent(기존) | 낮 틴트(day 0.55) | 밤 틴트(night 0.36) | 밤 하늘 틴트 |
  |---|---|---|---|---|
  | 유배도 | 0.72, 0.82, 0.88 (청회·안개) | 0.947, 1.016, 1.057 | 0.965, 1.010, 1.038 | 0.880, 0.974, 1.097 |
  | 더 큰 섬 | 0.82, 0.44, 0.28 (붉은 단풍) | 1.292, 0.902, 0.738 | 1.191, 0.936, 0.828 | 0.955, 0.949, 1.028 |
  | 강화도 | 0.56, 0.74, 0.72 (녹회·갯벌) | 0.900, 1.045, 1.029 | 0.935, 1.029, 1.019 | 0.870, 0.980, 1.091 |
  | 한양 본토 | 0.50, 0.46, 0.44 (잿빛·묵은 황토) | 1.036, 0.989, 0.965 | 1.023, 0.993, 0.977 | 0.899, 0.968, 1.077 |
- `_bg_v2_grade()`는 마지막에 이 틴트를 기존 `mod`(modulate)에 곱하기만 한다 — **새 draw call 0**(밤 프레임 v2 텍스처 사각형 29개 그대로, 상한 36 이하). `_bg_v2_island_grade_for_current()` 캐시(섬·phase 변경 시에만 재계산)로 프레임 비용은 측정 오차 이내.
- 밤 가독성: 밤 틴트 루마 1.000 유지(밤을 더 어둡게 하지 않음) · 밤 지면 `mod` 루마 0.45 전 섬(0.30~0.55) · 캐릭터 밤 최소 루마 하한 `READ_NIGHT_MIN_LUMA = 0.34` 그대로 · 밤 하늘 틴트 B ≥ R(남색 유지) · 기존 S33 시간대 그레이딩 단언 전부 통과.
- `data/balance.json`에 `bg_v2_island_grade` 강도 설정(day_strength 0.55 · night_strength 0.36 · night_sky_cool · night_sky_accent_mix 0.12 · night_sky_luma 0.96) 추가.

## 2. 이야기 조각 6종 도감 (스토리 도감)
- `get_story_codex_entries()`: `regions[i].island_events[].story` 4개(유배도 '한양이 불타던 밤' · 더 큰 섬 '표범 사냥꾼의 노래' · 강화도 '한강 뱃길의 지도' · 한양 본토 '어보의 기록') + `exploration_events.events[].story` 2개('떠도는 나그네의 노래' · '보부상의 마지막 편지')를 데이터 그대로 추출.
- UI: `이야기 도감` HUD 버튼(우측, 월드맵·개발자 버튼 아래, 단축키 **K**) → `story_codex_overlay`(어두운 딤 + 금테 패널, 2열×3장 카드, `닫기 (Esc)` 버튼). 열 때만 `_refresh_story_codex()` 실행.
  - 수집 완료: 제목=`story`, 본문=`label`(예 '유배의 이야기 조각 — 한양이 불타던 밤') + 출처 — **둘 다 balance.json 기존 텍스트 그대로, 새 스토리 문구 0건**.
  - 미수집: `미수집` + 힌트만 — 섬 이벤트는 `"유배도 · 섬 이벤트"` 식(섬 이름·출처), 탐험 이벤트는 `"탐험 이벤트 · 동쪽 끝자락"`. 제목·본문 스포일러 없음.
  - 진행률 `수집 N/6` 표시. Esc 또는 K로 닫기. 열려 있는 동안 이동·드롭 입력 차단(`_get_move_axis` 0 · `_unhandled_input` 조기 반환).
- 닫힘 상태(평상시 플레이)에서는 오버레이 숨김 + 프레임마다 하는 일 0(`story_codex_refresh_count` 증가 0).

## 3. `world_map.island_desc` · `regions[i].unlock_features` 표시
- 헬퍼 `get_world_map_island_info(idx)` — `world_map.island_desc[4]` + `regions[idx].unlock_features`(총 18줄)를 원문 그대로 반환.
- **월드맵(`WorldMapCanvas`)**: 섬 지도를 상단 영역(`MAP_DISPLAY_POS`, 4섬 고정 배치 — 섬·이름표끼리 겹침 0)으로 재배치하고, 하단(342px~)에 4열 정보 카드를 그린다. 각 카드 = `{단계} {섬}` 헤더 + `island_desc` + `해금: …`(unlock_features를 `·`로 연결, 공간 부족 시 공백 경계 자동 줄바꿈). 카드 겹침 0 · 지도 라벨 최저 336px < 카드 상단 342px · 카드 안 텍스트 높이 전부 수용.
- **섬 진입 안내**: `get_island_entry_notice(idx)` = 기존 `campaign.stage0_banner/stage_banners`(제목) + `island_desc` + `해금: unlock_features`. `_announce_stage_start()`(새 게임·재시작)와 `sail_to_region()`(상륙, 한강 뱃길 포함)에서 `show_island_entry_notice(idx)` 호출 → 상단 중앙 패널(y 120~226px, 알림 228px 미침범)에 표시. 표시 중에는 기존 배너·힌트·적시 알림을 잠시 숨겨 겹침/스팸 없음. 8초(`play_notify.island_entry_sec`) 뒤 자동 해제. `banner_override_text`는 기존대로 유지(테스트·호환).

## 4. 검증
- **누적 회귀 1250/1250 PASS** (기존 1241개 단언 수정 없이 통과 + 신규 S35 9개). 로그: `sprint35/tests-pass.txt`
  - S35-1 ×3: 4섬 낮 틴트 최소 차 0.047 · 밤 틴트 최소 차 0.030 · 밤 지면 grade 최소 차 0.012 · 밤하늘 B≥R · 밤 가독성(지면 루마 0.45, 캐릭터 하한 0.34) · 새 draw call 0(29==29≤36)
  - S35-2 ×3: 6종 데이터(섬 4+탐험 2, 기존 문구 그대로) · K 열림(수집 2/6, 카드 6장, 수집 2·미수집 4, 스포일러 0) · Esc 닫힘·갱신 0회(비용 0)
  - S35-3 ×3: `island_desc` 4/4·`unlock_features` 18줄 누락 0 · 월드맵 카드 4장(겹침 0·텍스트 수용·전문 노출·실제 프레임 4장) · 진입 안내 4섬 누락 0·상륙 표시·y 120~226·8초 자동 해제·시작 안내
- **성능** `tools/perf_bench.gd` night 100/160 · 3회 교차 중앙값(`f00ab8b` 대비, main.gd만 교체):
  | | before | after | 델타 |
  |---|---:|---:|---:|
  | night 100 draw_ms | 2.946 | 2.892 | −0.054 (−1.8%) |
  | night 100 frame_ms | 3.761 | 3.676 | −0.085 (−2.3%) |
  | night 160 draw_ms | 3.951 | 3.938 | −0.013 (−0.3%) |
  | night 160 frame_ms | 5.071 | 5.049 | −0.022 (−0.4%) |
  - 전 항목 음수/오차 이내 — draw/frame 비용 증가 0. bench: `sprint35/perf-{before,after}-rep{1..3}.{json,txt}`, 요약 `perf-summary.txt`, 스크립트 `perf_run.sh`.
- **스크린샷** `/workspace/kingdom-of-joseon-screenshots/sprint35/` (로컬 Godot 4.8 GL 렌더 · Xvfb + llvmpipe · 1280×720, 원격 브라우저 미사용):
  - 4섬 낮/밤: `s35-island{0..3}-{day,night}.png` · 비교 시트 `s35-islands-day-compare.png` · `s35-islands-night-compare.png`
  - 이야기 도감: `s35-story-codex-open.png` (2개 수집 + 4개 미수집 힌트)
  - 월드맵 안내: `s35-worldmap-info.png` (4섬 desc + 해금 카드)
  - 섬 진입 안내: `s35-island-entry-banner.png` (더 큰 섬 상륙 직후)
  - `tests-pass.txt` · `perf-*` · `capture35.{gd,log}` · `run_capture.sh` · `deploy.log` · `pck-probe.txt`

## 5. 솔직한 한계
- 섬 색감은 기존 배경 텍스처 15종을 그대로 쓰고 modulate 틴트만 곱하는 방식 — 섬 전용 배경 그림(예: 단풍잎·갯벌·폐허 전용 텍스처)은 아니다. 유배도·강화도·한양의 낮 틴트 차이는 색조 차(청회 vs 녹회 vs 잿빛, 최소 채널 차 0.047)로 은은한 수준이며, 더 큰 섬(붉은 단풍)이 가장 뚜렷하다.
- 이야기 조각 데이터에 긴 본문이 없어 수집 카드의 '본문'은 기존 이벤트 `label` 문구를 그대로 보여준다(새 이야기 산문은 쓰지 않음).
- 월드맵 섬 배치는 4섬 고정 좌표(`MAP_DISPLAY_POS`) — 섬이 5개 이상으로 늘면 fallback 축소 배치를 쓰지만, 그 경우 겹침 검증은 다시 필요하다.
- 실기기 터치·모바일 성능·오디오 청취, 웹 라이브 실물 재캡처는 이번에도 미검증(로컬 Godot GL 렌더 기준).
- 조건부 히든 이벤트·한강 뱃길 미니 스테이지·섬별 고유 목표/보스/엔딩은 여전히 범위 밖(미구현).

## 6. 배포 / 해시 (2027-01-02)
- 라이브: https://minkh-pixel.github.io/kingdom-of-joseon/ — 원격 브라우저로 타이틀 화면 로드 확인(`sprint35/live-01-title.png`), **HTTP 200 · `mainPack 'index.pck?v=1897728&h=15614aed'`** (타이틀 뒤 HUD에 새 `이야기 도감` 버튼 노출)
- **main `f022095`** (코드·테스트·문서 `342b45c` → 웹 빌드 `b787c62` → 핀 `f022095`) / **gh-pages `ada6096`** (빌드 `cd8ea1a` → 핀)
- **index.pck 1,897,728B `h=15614aed`** — 직전 1,882,496B(`15f1ab37`) 대비 **+15,232B(+0.81%)**. Pages / raw@cd8ea1a / jsDelivr@cd8ea1a / fastly@cd8ea1a / raw@ada6096 / jsDelivr@ada6096 모두 `15614aed` 일치
- `export_presets.cfg` exclude(`docs/*, assets/chars/*, data/chars_v2.json`) 그대로 — pck 검색: `chars_v2` 0 · `assets/chars/` 0 · `test_core_loop` 0 · `design-references`/`docs/`/`.webp` 각 1건은 `data/chars_sheet_v1.json`의 source 표기뿐. pck에 `bg_v2_island_grade`(1) · `island_desc`(1) · `unlock_features`(4) 포함 확인, 프로젝트 스크립트에서 신규 메서드 8종 로드 확인(`sprint35/pck-probe.txt`)
- 배포 로그: `sprint35/deploy.log` (빌드·커밋·핀 스크립트 실행 후 정책 거부로 첫 `git push`가 막혀, github 스킬 확인 뒤 `main`/`gh-pages` 푸시와 해시 검증을 이어서 수행)
