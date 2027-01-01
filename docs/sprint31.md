# 킹덤오브조선 — Sprint 31 (36~39번) 구현·검증

기준선: Sprint 30 `main f0d939e` (누적 회귀 **1121/1121 PASS**) → Sprint 31 완료 후 **1158/1158 PASS** (신규 Sprint 31 검사 31개 + 의도된 갱신 6개).
**35번 최종 전투(큰 귀문 안쪽 전투)는 이번에도 구현하지 않았습니다 (별도 확정 대기).**

---

## 36) 궁장 → 장군 전환 + 장군 조우 연출

### 이름 전환 (플레이어 표시 문구 전수)
- `balance.json`: `general.name` `"궁장"` → `"장군"`, 섬 `unlock_features` · 2섬 `general_join.label/banner` · `campaign.intro` · `campaign.roadmap[].desc` · `future_plan` 문구.
- `scripts/main.gd`: 표시 문자열 13곳 치환 — 타이틀/캠페인 인트로(밸런스), 합류 안내(적시 알림 3단계: 58/86), 발견·합류 배너, 플로팅 텍스트 `"장군 합류!"`, 고립 이름표 `"장군 (고립) — 도깨비와 맞서는 중"`, 합류 가이드, 일반 이름 기본값.
- 은둔자 장수 문구 정리: `"궁장이 장수로 각성"` → `"장군이 각성"` / `"옥 3개를 바치면 장군 각성"` / 탐험 요약 `"· 장군 각성"`.
- **내부 코드명·변수·테스트 식별자는 유지**: `general*`, `general_join*`, `has_general`, `archer_shop_requires_general`, 주석의 `궁장` 표기 등.
- 합류 위치(`x=3036`)·합류 방식(도깨비 2마리 처치)·완료 효과(부하 무관 1명 합류, 활 상점 개방)는 그대로.
- 검증: `JSON.stringify(balance.data)` 및 `get_campaign_intro_text`·`get_title_intro_text`·`get_general_join_guide_text`·`get_hermit_guide_text`·`get_stage_hud_text`·`get_job_hud_text`에 `'궁장'` 0건 (S31-36 검사 10개).

### 장군 조우 연출 (1.6초 · `general.encounter_fx_sec`)
- `_play_general_encounter(kind, x)` / `get_general_encounter_fx_state()` / `_draw_general_encounter_fx()`, 타이머 `general_encounter_fx`(step_simulation에서 감소, 1.0~2.0초로 클램프).
- **발견(found)** — 합류 지점 반경 진입(`_start_general_join_event`): '장군 발견!' 배너와 동시에
  ① 금빛 확산 고리 2겹(시차) ② 위→아래 금빛 빛줄기 3줄 ③ 흩날리는 금빛 입자 8개 + `spark` 파티클 12 ④ 이름 위 금빛 후광 + `"장군 조우!"` 강조 이름표.
- **합류(joined)** — 도깨비 2마리 모두 처치(`_complete_general_join`): 같은 연출로 `"장군 합류!"` 강조 이름표(기존 합류 배너·플로팅 텍스트·흔들림·win 소리와 연결).
- 연출은 1.6초 뒤 스스로 끝나고 합류 이벤트·전투는 계속 진행 — 플레이를 막지 않음.
- 장군 스프라이트에 **청록 깃발 + 금빛 테두리·금빛 허리띠** 추가(포인트 컬러). 고립 실루엣 깃발도 같은 청록+금.
- 테스트: S31-36 — 이름·문구 누락 검사, 합류 지점 x=3036 유지, 발견 연출 1.0~2.0초·진행·자동 종료, 합류 연출·배너, 함수 존재.

---

## 37) 인트로 배경 비침 이슈 수정

### 재현 조건 (수정 전)
- 라이브(Sprint 30) `https://minkh-pixel.github.io/kingdom-of-joseon/` · 브라우저 창 **1920×945** (논리 뷰 1462.9×720, `stretch canvas_mode=canvas_items / aspect=expand`).
- `새 게임 시작` 직후 **장면 1 끝(패닝 cam_pan → +110)** 또는 **장면 2 시작(패닝 +60)**: 왼쪽 가장자리에 게임 배경(하늘 RGB 157,180,195) 띠가 보임.
  - 실측: 장면 2 초반 캡처에서 왼쪽 **5~9px** 띠, 장면 1 끝(패닝 +110, 논리 기준 61px)은 더 넓음. (스크린샷 `s31-before-01-intro-s1-pan-end` · `s31-before-01-intro-s1-pan-late`)

### 원인
- `_draw_intro_scene()`이 장면 배경을 `view_l = cam_x - 780`, `view_w = 1560` 고정 폭으로만 칠했는데,
  `cam_x = base_cam + cam_pan` (최대 +110)이라 배경이 오른쪽으로 밀려 왼쪽 `[base-780, base-780+cam_pan]` 구간이 비었다 → 그 아래의 게임 배경이 비침.
- 세로도 `-260..740` 고정이라 세로가 늘어나는 비율(4:3 = 논리 1280×960 → y −120..840)에서 아래쪽이 덮이지 않음.
- 한편 일반 `_draw()`도 `view_w=1560` 고정 → 논리 폭이 1560을 넘는 창(20:9 1600×720, 21:9 1680×720)은 좌우가 칠해지지 않음.

### 수정
- `get_visible_world_half_width(margin)` — 실제 뷰포트 논리 폭/2 + 여유 (헤드리스·미확정 시 기존 780 = 기준선 유지).
- `get_visible_world_y_span(margin)` / `get_intro_vertical_cover(span)` — 세로 커버(위, 높이).
- `get_intro_cover_span(base_cam, cam_x, half_override=-1)` — `min(base-half, cam_x-780) - 60` ~ `max(base+half, cam_x+780) + 60`.
- `_draw_intro_scene()`: 위 커버로 4장면 하늘·지면·바다·숲·페이드 아웃 레이어를 모두 채움, 지면 높이 `ground_h = view_bot - ground_y`, 장면 3 숲 타일 수를 화면 폭에 맞춰 확장. 요소 배치는 `cam_x` 기준 그대로(패닝 유지).
- `_draw()`: `view_l/view_w`를 `get_visible_world_half_width(60)` 기준으로, 하늘 밴드·지면 깊이도 세로 span 기준(헤드리스 720은 기존과 동일값 → 기준선 성능 동일).
- 테스트: S31-37 — 비율 6종(1280×720 · 1462.9×720 · 1600×720 · 1680×720 · 4:3 · 1024×720) × 패닝 7종(−70~+110) 전 42조합 커버 검증 + 세로 커버 3종 + 재현 조건(패닝 +110에서 예전 왼쪽 커버 330 → 새 커버 160).
- 라이브 수정 후 스크린샷: `s31-after-01-intro-s1-hanyang-settled-2027-01-01-212220.png`(장면 1 마지막 패닝 +110) · `s31-after-02-intro-s2-exile-settled-2027-01-01-212246.png`(장면 2 패닝 +60→-30) — 좌우 가장자리 띠 0px (PIL 픽셀 검사 leakcols 0, 전·후 확대 비교 `s31-before-02-left-edge-zoom.png` / `s31-after-02-left-edge-zoom.png`).

---

## 38) 인트로 장면 수동 넘기기

- `balance.intro_flow`: `manual_advance: true`, `advance_fade_sec: 0.45`, `advance_label: "넘어가기"`, `finish_label: "시작하기"`, `advance_hint`.
- 흐름: `begin_intro()` → 장면 연출(패닝·이동·타이핑·불티)을 `sec` 동안 재생 → `settled`(진행 100%)가 되면 **마지막 상태 유지**(자막 전문, 어보 발광, 모닥불·엽전·숯불 연출은 `anim_time`으로 자연스럽게 계속 루프) → **플레이어 입력을 기다림**. 자동으로 넘어가지 않음.
- 입력: **[넘어가기 ▶]** 버튼(316×64 논리 · 금빛 · 글자 26) / **Enter** / **Space** → `advance_intro()`: 0.45초 페이드 아웃 뒤 다음 장면(페이드 인 0.8초부터). 전환 중 중복 입력 무시.
- 마지막(4) 장면: 버튼 **`시작하기 ▶`** (`get_intro_advance_label()`), Enter/Space/버튼 → `finish_intro(false)` 게임 시작.
- **Esc = 전체 건너뛰기**, 패널 우측 상단 **[전체 건너뛰기 (Esc)]** 버튼 그대로 — 어느 장면에서든 즉시 본진 시작 + 보부상 엽전 2닢 1회 지급(`_grant_intro_rewards` 합계 기준).
- 보부상 엽전 2닢: 보부상 장면을 **마칠 때**(넘어가기/스킵/종료) 1회 지급 — 중복 없음.
- 연출 끝나면 버튼이 `modulate` 0.86↔1.00 으로 숨쉬듯 빛나 '이제 넘어갈 수 있다'를 표시.
- `get_intro_stage_state()`에 `manual · settled · can_advance · is_last · advance_fade · advance_label` 추가 (그리기·테스트 공용).
- 의도된 테스트 갱신: S24-3 자동 완료 → 4장면 대기 + `시작하기` 진입 / S30-32 자동 전환·스킵 키 → 수동 전환·Enter/Space = 넘어가기·Esc = 전체 스킵·28초 대기. 신규 S31-38 테스트 11개.
- 라이브 스크린샷(모두 '연출 종료 후 마지막 상태에서 대기' 화면): `s31-after-01-intro-s1-hanyang-settled-2027-01-01-212220.png`(1장면 폐허 한양, 패닝 +110, `넘어가기 ▶`) · `s31-after-02-intro-s2-exile-settled-2027-01-01-212246.png`(2장면) · `s31-after-03-intro-s3-peddler-settled-2027-01-01-212310.png`(3장면) · `s31-after-04-intro-s4-base-enter-start-button-2027-01-01-212330.png`(4장면, 버튼 `시작하기 ▶`) · `s31-after-07-play-day-island1-2027-01-01-212346.png`(`시작하기 ▶` 클릭 후 게임 진입). 1장면→2장면→3장면→4장면 전환은 라이브에서 Enter 키로 수행.

---

## 39) 전체 디자인 업그레이드 본격 적용

### 적용한 범위 (전 섬 4종 · 낮/해질녘/밤/새벽)
| 항목 | 내용 |
|---|---|
| 차분한 색조(배경 채도 절제) | `gfx_s31.mute` **낮 0.20 · 해질녘 0.14 · 밤 0.06 · 새벽 0.12** — 하늘·산 3층·풀·흙·깊은 땅까지 mute (Sprint 30 프로토타입 0.16/0.06에서 확대, 모든 시간대) |
| 포인트 컬러 | 금빛(엽전·어보) · 보랏빛(귀문 글로우 호흡) · 따뜻한 횃불 · **청록 장군 깃발+금빛** · **단청 4색(청록·쪽빛·주홍·금)** |
| 다층 배경 | 기존 5층 패럴랙스 + 섬별 배경 레이어 + **원경 한옥 처마 실루엣 3채**(수평선, 비한양 섬) + **섬별 수평선 안개 띠 3겹**(`fog_alpha_by_island`: 유배도 .16 · 단풍 .07 · 강화도 .17 · 한양 .09 — 밤 ×0.55, 해질녘 ×1.15, 새벽 ×1.20) |
| 물 반사·조명 | 기존 물 반사 스트립·달빛 기둥·횃불 조명·본진 불빛 유지 (밤·해질녘 횃불 glow 그대로) |
| 환경 애니메이션 | 떠다니는 빛 입자(단계별 색: 낮 금빛 · 해질녘 주황 · 밤 푸른빛 · 새벽 분홍, 개수 10/12/8/10) · 바람결 줄 3개 · 본진 모닥불 **불티 6개**(밤·해질녘) / **연기 2줄기**(낮) · 기존 전경 갈대·흐르는 안개 3겹 |
| 한옥 지붕·단청 포인트 | `_draw_dancheong_eave()`: **본진**(2단계 처마 116px + 3단계 2층 88px) · **성황당(사당)** 52px · **궁궐 문 랜드마크** 80px · **성루(2단계+)** — 단청 4색 교차 띠 + 금빛 처마선 + 금빛 치미(용마루 끝). 밤 감광 0.55 · 해질녘/새벽 0.78 |
| 성능 가드 | 헤드리스 draw 호출 +약 35개(안개 6 + 원경 한옥 9 + 환경 입자 19 + 단청은 화면 안 구조물만). `perf_bench` 전·후 표 아래 — 프레임 비용 증가 없음(노이즈 범위) |

### 성능 벤치 (Sprint 30 `perf-after-gfx` → Sprint 31 `perf-after-s31`, 헤드리스 CPU ms/프레임)
명령: `godot4 --headless --fixed-fps 60 --path . --script res://tools/perf_bench.gd -- --counts=10,30,60,100,160 --frames=90 --sim=240 --modes=day,night --out=...`

| 모드 | N | sim 전→후 | draw 전→후 | frame 전→후 | frame Δ |
|---|---|---|---|---|---|
| day | 10 | 0.180 → 0.179 | 0.663 → 0.676 | 0.910 → 0.917 | +0.8% |
| day | 30 | 0.276 → 0.270 | 0.708 → 0.746 | 1.040 → 1.087 | +4.5% |
| day | 60 | 0.390 → 0.386 | 0.867 → 0.881 | 1.351 → 1.354 | +0.2% |
| day | 100 | 0.558 → 0.553 | 0.985 → 1.008 | 1.643 → 1.657 | +0.9% |
| day | 160 | 0.833 → 0.809 | 1.188 → 1.222 | 2.089 → 2.123 | +1.6% |
| night | 10 | 0.195 → 0.189 | 0.932 → 0.897 | 1.191 → 1.138 | -4.5% |
| night | 30 | 0.382 → 0.353 | 1.029 → 1.036 | 1.370 → 1.370 | 0.0% |
| night | 60 | 0.660 → 0.630 | 1.377 → 1.325 | 1.907 → 1.828 | -4.1% |
| night | 100 | 1.163 → 1.108 | 1.724 → 1.626 | 2.494 → 2.325 | -6.8% |
| night | 160 | 2.226 → 2.347 | 2.282 → 2.318 | 3.400 → 3.500 | +2.9% |

- 반복 3회 샘플(같은 명령): night 160 frame **3.50 / 3.26 / 3.30ms**, draw 2.32 / 2.20 / 2.24ms, sim 2.35 / 2.14 / 2.13ms — 1회차의 +0.10ms는 측정 노이즈 범위(중앙값 3.30 = Sprint 30 대비 −3%). day 160 frame 2.12 / 2.10 / 2.02ms.
- 결론: Sprint 30 성능 개선(sim 6.76→2.3ms, frame 5.71→3.4ms) 유지. 신규 그리기는 draw ±0.02~0.04ms 이내(전역 컬링: 화면 안 구조물만 단청, 안개·입자는 고정 개수).
- 로그: `sprint31/perf-after-s31.{txt,json}`, `perf-after-s31-rep1/2.json`, 비교 기준 `sprint30/perf-after-gfx.{txt,json}`.

### 아직 남은 부분 (후속 가능 항목)
- 물 반사 스트립 세분화·수면 굴절(모바일 GPU 실측 후), 소나무 능선 전용 패럴랙스 층(마지막 순위).
- 섬별 고유 한옥 구조물(강화 돛배 정박지·한양 궁궐 잔해 더 자세한 기와·단청), 조선소·판옥선 단청 포인트.
- 계절(봄·여름·가을·겨울)별 포인트 컬러 팔레트 세분화, 비·눈 날씨와 안개 띠 연동.
- 개체 다수일 때 횃불 불티/연기 추가(현재는 본진 1곳만), 물고기·새·반딧불 상한 조정.
- 4:3·20:9 외 실제 기기(모바일 가로)에서의 GPU 비용과 터치 버튼 크기 실기 확인.

---

## 테스트 · 빌드 · 배포
- 헤드리스 누적 회귀: **1158/1158 PASS** (`kingdom-sprint31-tests-1158pass.txt`). 신규 Sprint 31 검사 31개(36: 10 · 37: 4 · 38: 11 · 39: 6) + 의도된 갱신(36 이름 7단언 · 38 인트로 자동→수동으로 검사 6개 증가).
- 웹 빌드/배포: `tools/build_deploy.sh` — 해시는 완료 보고 참조.
- 산출물: `/workspace/kingdom-of-joseon-screenshots/sprint31/`.

---

## 배포 (최종)
- `main`: `5b69cf4`(Sprint 31 구현·테스트) → `196fb94`(인트로 패널 높이 166으로 축소 — 지면 540 위 인물 연출을 가리지 않게) → `fe17724`(웹 빌드 v2) → **`8ad43c9`**(pck 미러 핀 `bc10dec`)
- `gh-pages`: **`73b726a`** (미러 고정 커밋 `bc10dec`)
- `index.pck`: **1,737,044B · sha256 `c4c323ec`**
  - Pages `https://minkh-pixel.github.io/kingdom-of-joseon/index.pck` → c4c323ec ✅
  - raw@bc10dec / raw@73b726a / jsDelivr@bc10dec / fastly@bc10dec / gcore@bc10dec → 모두 c4c323ec ✅
  - Pages index.html `'mainPack': 'index.pck?v=1737044&h=c4c323ec'`, `pckMirrors` = jsDelivr/fastly/raw @bc10dec ✅
- `index.wasm.gz`: 미변경 **9,550,068B · sha256 `4a7d6093`** — `wasmGzMirrors` 핀 `9b97ddd` 유지, jsDelivr/fastly/gcore/raw@9b97ddd 모두 4a7d6093 ✅
- (참고: 1차 배포 `a6e1da4`→`bdfaf5e` / gh-pages `31bbff9` / pck `55d55a29`는 패널 높이 조정 전 빌드로 2차 배포가 대체. 로그 `deploy.log` → `deploy2.log`)

## 산출물 (`/workspace/kingdom-of-joseon-screenshots/sprint31/`)
- 테스트: `kingdom-sprint31-tests-1158pass.txt`
- 성능: `perf-after-s31.{txt,json}` · `perf-after-s31-rep1.json` · `perf-after-s31-rep2.json` (비교 기준 `sprint30/perf-after-gfx.{txt,json}`)
- 배포 로그: `deploy.log`, `deploy2.log`
- 인트로 37번 수정 전(라이브 Sprint 30): `s31-before-01-intro-s1-pan-end-2027-01-01-210105.png` · `s31-before-01-intro-s1-pan-late-2027-01-01-210138.png`(왼쪽 5~9px 게임 하늘 띠) · `s31-before-02-left-edge-zoom.png` · `s31-before-00-title-2027-01-01-210012.png`(타이틀 '궁장' 문구) · `s31-before-01-intro-s1-pan-2027-01-01-210029.png`
- 인트로 37·38번 수정 후: `s31-after-01-intro-s1-hanyang-settled-…212220.png` · `s31-after-02-intro-s2-exile-settled-…212246.png` · `s31-after-03-intro-s3-peddler-settled-…212310.png` · `s31-after-04-intro-s4-base-enter-start-button-…212330.png` · `s31-after-02-left-edge-zoom.png` · `s31-after-00-title-…212159.png`
- 36번 장군: `s31-after-05-general-encounter-found-fx-…212434.png`(발견 배너·합류 안내) · `s31-after-05b-general-join-fx-debug-…212444.png`(합류 배너 '장군 합류!' · 장군 이름표 · 청록 깃발) · `s31-after-05c-general-join-banner-crop.png`(크롭) · `s31-after-08-island2-day-town-dancheong-general-…212532.png` · `s31-after-08b-dancheong-hanok-zoom.png`(장군 깃발·단청 확대)
- 39번 디자인(4섬·낮/밤): `s31-after-07-play-day-island1-…212346.png`(유배도 낮) · `s31-after-08-…island2-day…212532.png` · `s31-after-09-island2-night-…212554.png` · `s31-after-10b-island3-ganghwa-day-clean-…212642.png` · `s31-after-11-island3-night-…212703.png` · `s31-after-12-island4-hanyang-day-…212734.png` · `s31-after-13-island4-hanyang-night-…212759.png` (디버그 HUD 포함 원본 `s31-after-10-island3-day-…212632.png`은 참고용)
- 작업 스크립트·중간 저장: `work/` (`patch_*.py`, `main.gd.s30`, `balance.json.s30`, `test_core_loop.gd.s30`)

## 주인님이 직접 확인할 점
1. 인트로 4장면을 직접 넘겨 보며 — 자막을 다 읽을 시간이 충분한지, [넘어가기 ▶]/[시작하기 ▶] 버튼 위치·크기(모바일 가로에서 손가락으로 누르기 편한지), 0.45초 전환 페이드 속도.
2. 2섬 장군 합류 지점(x=3036)에서의 1.6초 금빛 조우 연출이 과하지 않고 '발견'이 확실히 느껴지는지, 이름 '장군'·'장군 합류!', 은둔자 장수 문구 '장군 각성'이 자연스러운지.
3. 전체 톤: 낮 mute 0.20이 너무 흐리거나 칙칙하지 않은지, 단청(본진·사당·궁궐문·성루) 밀도, 빛 입자·바람결·안개 강도.
4. 실제 휴대폰 가로(20:9)에서 인트로 좌우 가장자리와 인트로 패널(논리 1000×166) 배치.
5. 35번 최종 전투는 이번에도 미구현 — 기획 확정이 필요.

## 미검증 한계
- 모바일 실기기 터치·스와이프·실기 FPS는 미측정(헤드리스 CPU 벤치 + 1920×945 Chrome 스크린샷만 확보). 버튼 터치 영역은 논리 px(244×58, 약 320×76 물리 px @1.31배) 기준으로만 확인.
- 1920×945 외 화면 비율(1280×720·1600×720·1680×720·4:3·1024×720)은 브라우저 세션 크기가 고정이라 실제 캡처를 못 했고, 커버 계산 함수의 단위 테스트(6비율×7패닝=42조합 + 세로 3종)로만 검증.
- 오디오는 변경 없음(미청취). 색약 대비·장시간 누적 draw 비용·모바일 GPU의 알파 레이어 비용은 미검증.
- 1·2장면 라이브 캡처는 '연출 종료 후 마지막 상태' 기준이며, 조우 연출의 1.6초 애니메이션 중간 프레임은 스크린샷 지연 때문에 잡지 못함(발견 배너·합류 직후 화면·확대 크롭으로 대체).
