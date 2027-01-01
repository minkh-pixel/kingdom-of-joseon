# Sprint 34 Fix — 검은 배경 사각형 제거 + 플레이 수정 3종

작업 근거: `뮤즈8188 seq 218` (1번 · 3-1/3-2/3-3) · 기준선 `b83dcce` (Sprint 34A)

## 1. 캐릭터 뒤 검은 사각형/검은 후광 제거
- `scripts/main.gd`에서 `_draw_char_outline_box` / `_draw_char_outline_span`(Sprint 33 가독성 패스의 순검정 사각 박스, 색 `READ_OUTLINE_COL = (0.045,0.040,0.065,0.94)`) **함수 2개 삭제**, 호출 **18곳 삭제**(큰/작은 귀문, 호조 금고, 고목, 가판대, 목책, 석벽, 망루, 행상인, 장군, 본진, 유닛 6직업, 도깨비 4종, 세자).
- `READ_OUTLINE_PX` 상수 삭제, `get_readability_config()`의 `outline_col`/`outline_px` → `outline_boxes: false`. `READ_OUTLINE_COL`은 활·창·깃발의 얇은 밑선(디테일 외곽)에만 사용.
- 유지: 접지 그림자 `_draw_char_shadow`, 림라이트 `_draw_char_rim/_draw_char_shoulder_rim`, 중경 저대비/안개 띠(`READ_PINE_FOG_*`), 밤 최소 밝기(`_read_char_col`, `READ_NIGHT_MIN_LUMA`), 야간 등불 풀.
- 실측 프레임(라인업): 검은 외곽선 박스 `0` (이전 22) · 림라이트 27 · 접지 그림자 23 · 밤 등불 풀 2 · 물 반사 줄기 14 · 배율 변환 누수 0.

## 2. 주머니 가득 시 엽전 자석 차단
- `has_coin_room()` 추가: `king_coins < get_coin_capacity()`.
- `_update_dropped_coins()`의 자석 조건에 `has_coin_room()` 추가 — 주머니가 가득 차면(엽전 자리 0) 비-미끼 드랍 엽전이 세자 쪽으로 끌려오지 않고 그 자리에 남는다. 빈 자리가 생기면 같은 프레임 조건으로 자석·회수가 재개.
- 검증(S34F-2): 20/20 가득 상태에서 x=-80 엽전이 1.2초 동안 **0.0px 이동**(바닥 유지), 1칸 비우면 끌려와 회수(king_coins 20 복귀).

## 3. 활잡이 성벽 앞 자연스러운 소폭 중첩 대열
- `data/balance.json` `squad`:
  - `archer_defense_slot_spacing`: 26.0 → **21.0**
  - `archer_defense_slot_jitter`: **[0.0, 2.0, -1.5, 1.0, -2.0, 1.5]** (슬롯 index별 고정, 동·서 거울 대칭)
  - `archer_defense_slot_depth`: **[0.0, 2.0, 1.0, 3.0, 1.5, 2.5]px** (그리기 전용 y(발밑) 오프셋)
- `get_archer_slot_x(side,index)` = `inner_wall_x - side*(70 + index*21 + jitter[index])` · `_set_archer_slot()`가 `archer_slot_depth` 저장 · `_draw_unit()`에서 활잡이만 `gy += archer_slot_depth`(그림자·림·이름표 포함, 걷기/사격 중에도 동일).
- 동·서 균등 분배(서 ceil · 동 floor)와 야간 슬롯 고정(S27)은 그대로.
- 검증(S34F-3, 5명): 서 3 `-942 / -919 / -901.5`, 동 2 `919 / 942` (거울 대칭), 간격 **17.5~23.0px**(등거리 26 아님, 16px 이상 유지로 구분 가능), 깊이 y `[0 / 2 / 1]px`.

## 4. 화차 성벽 가까이 전진 배치
- `layout.fire_cart_sites`: `[-506.0, 506.0]` → **`[-972.0, 972.0]`** (성벽 ±1012 안쪽 **40px** — 무관 성벽 찌르기 40px 규칙과 동일, 벽 두께 34의 안쪽 면에서 6px 여유). `fire_cart.sites`도 동일하게 갱신, `fire_cart.wall_inside_margin: 40.0`.
- 전진량: 중심에서 성벽 쪽으로 **466px**(서·동 대칭). 활잡이 슬롯은 안쪽 70px부터 시작하므로(`-942/-919/...`) 화차와 겹치지 않고, 화차 사거리(1단계 520 · 2단계 620)로 성벽 밖 **480 / 580px**까지 타격.
- 화차(±972)와 성벽(±1012)이 55px 엽전 투입 반경 안에 함께 들어오므로 `_resolve_coin_interaction`에서 **더 가까운 쪽이 엽전을 받도록** 수정(성벽 공사·화차 건설 상호 방해 없음).
- 검증(S34F-4): 배치 `±972`, 성벽 안쪽 40px, 성벽 밖 380/480px 적 실제 명중(1단계·2단계), 성벽/화차 엽전 가까운 쪽 선택 true/true.

## 테스트 · 성능 · 배포
- 누적 회귀 **1233/1233 PASS** (기존 1229 + 신규 S34F-1~4). 갱신된 기존 단언(최소 범위): S33-R4(외곽선 색/두께 → 박스 제거), S33-R8(outline ≥10 → ==0), S26-1·S26-4·S27-1(활잡이 26px 고정 좌표 → `get_archer_slot_x()` 기준), S15·S17·S19·S14 POI 간격 검사에서 `fire_cart` 쌍 제외(성벽 바로 안쪽 방어 설비).
- `tools/perf_bench.gd` night 100/160, 3회, `b83dcce`(교차 stash) vs 최종:
  - night 100: draw_ms 2.160→**2.152** (-0.4%), frame_ms 2.816→2.830 (+0.5%)
  - night 160: draw_ms 2.923→**2.856** (-2.3%), frame_ms 3.845→3.789 (-1.5%)
  (박스 제거로 draw_ms는 소폭 감소, 호스트 변동 범위 내)
- 배포: `main`·`gh-pages` 해시와 `index.pck` 해시는 최종 보고 참조. `export_presets.cfg` exclude에 `docs/*,assets/chars/*,data/chars_v2.json` 추가(레퍼런스·취소된 34B 잔여물이 pck에 들어가지 않음, 0건 확인).

## 스크린샷 (`/workspace/kingdom-of-joseon-screenshots/sprint34-fix/`)
- 로컬 GL 렌더 1280×720 (`before-*` = b83dcce, `after-*` = 수정 후): `01-day-town`, `02-night-town`, `03-lineup-day`, `04-lineup-night`, `05-west-wall-day`, `06-west-wall-night`, `07-east-wall-day`, `08-east-wall-night`
- 비교 합성: `compare-before-after-*`, `compare-crop-west-wall-*-2x.png`
- 로그: `kingdom-sprint34-fix-tests-1233pass.txt`, `perf-before/after-rep1~3.*`
