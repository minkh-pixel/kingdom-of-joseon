# 킹덤오브조선 — Sprint 34A: 로딩 경량화 · 해질녘 귀가 · 시간 신호 소리

기준선: `main 82dd2f3` / `gh-pages 1ace449` (`index.pck 5,633,672B h=4fbadc2e`, 누적 **1219/1219 PASS**).
이번 작업: **뮤즈8188 seq 210 ①로딩 경량화(최우선) + ③해질녘 귀가 & 시간 신호 소리**, 추가 지시(seq 213) 가독성 패스 성능 비용 확인.
유지: 디자인 v2 1단계 배경, 가독성 패스(중경 대비·밤 하늘·낮 물·수직 반사 줄기·림라이트·밤 최소 밝기), 낮 140초·밤 70초, 귀문 공략 AI, 40·41번 로직.
범위 밖(34B): ②캐릭터 9종 v2 스프라이트 교체, ④월페이퍼 형식 새 스토리 인트로 — 건드리지 않았습니다.

> 산출물: **`main f5a3d49`** (빌드 `ef5d51c` + 핀 `f5a3d49`) / **`gh-pages 7b949ed`**, `index.pck 1,824,632B h=cba55950`, pck 미러 핀 `@265694d`, 누적 **1229/1229 PASS**.
> 스크린샷·실측·성능·테스트 로그: `/workspace/kingdom-of-joseon-screenshots/sprint34a/`

---

## 1. 로딩 원인 실측 (기준선 82dd2f3)

### 1-1. `index.pck` 항목별 분포 (pck 디렉터리 파싱, 정확한 바이트)

| 항목 | 기준선 | 34A | 델타 |
|---|---:|---:|---:|
| **index.pck 총량** | **5,633,672 B** | **1,824,632 B** | **-3,809,040 B (-67.6%)** |
| ctex 텍스처 (배경 15 + 아이콘 3) | 3,849,852 B | 933,460 B | -2,916,392 B |
| └ 배경 15종 합계 | 3,827,054 B | 910,662 B | **-2,916,392 B (-76.2%)** |
| └ `bg_sky_day` | 825,322 | 118,770 | |
| └ `bg_sky` | 708,166 | 70,086 | |
| └ `bg_pine_mid` | 490,766 | 193,190 | |
| └ `bg_mtn_near` / `bg_mtn_far` | 367,784 / 336,482 | 78,066 / 47,954 | |
| └ `bg_water` / `bg_ground` / `bg_reflect` | 288,770 / 213,642 / 175,066 | 49,546 / 63,246 / 96,262 | |
| └ `bg_pine_frame_r/l` | 106,304 / 89,236 | 46,612 / 38,598 | |
| └ `bg_reeds_r/l/fringe` | 78,510 / 78,080 / 50,486 | 34,414 / 34,080 / 24,520 | |
| └ `bg_moon` / `bg_sun` | 14,030 / 4,410 | 10,078 / 5,240 | |
| 폰트 `fontdata` | 1,042,615 B | 135,486 B | -907,129 B (-87.0%) |
| 스크립트 `main.gdc` + `balance.gdc` | 624,843 B | 638,003 B | +13,160 B |
| `data/balance.json` | 105,206 B | 106,415 B | +1,209 B |
| 기타(리맵·씬·project 등) | ~10,956 B | ~11,268 B | |
| 오디오 파일 | 0 B | 0 B | 0 |

**원인**: Sprint 33 디자인 v2 1단계에서 미리 구운 배경 PNG 15장을 **무손실(lossless) 임포트**로 넣으면서 ctex가 3.83MB로 불어나 pck가 1.76MB → 5.63MB가 됐고, 여기에 원본 나눔고딕 TTF(2.05MB) 전체가 fontdata 1.04MB로 함께 실렸습니다. 하늘 2장(`bg_sky_day`·`bg_sky`)이 ctex만 1.53MB로 최대였습니다.

### 1-2. 최적화 구현

| 항목 | 구현 | 결과 |
|---|---|---|
| **배경 텍스처 Lossy 압축** | `assets/bg/*.png.import` 15종 전부 `compress/mode=1`(Lossy/WebP) · `lossy_quality=0.9` · `high_quality=false`. 해상도는 원본 유지(1280×720 등). `.import`를 git에 강제 추가해 재빌드에서도 동일하게 재현 | ctex 3,827,054 → **910,662 B (-76.2%)**. 알파 채널 무손실(alpha_maxdiff 0), 알파 가중(premultiplied) PSNR 37.9~55.4dB (sky 38.7 · sky_day 41.3 · pine_mid 40.9 · mtn_far 43.4 · water 39.8 · ground 37.9 · moon 47.5). 1:1 크롭 비교(`cmp_*_view.png`)와 라이브 낮/밤 스크린샷에서 육안 차이 없음 |
| **폰트 서브셋** | 게임 문자열(main.gd·balance.json·balance.gd)에 실제로 쓰인 946자(한글 814음절+ASCII+기호)만 담은 `assets/fonts/JoseonGothic-Regular.ttf`(pyftsubset, OFL 1.1·RFN에 따라 개명, `README-JoseonGothic.txt`)로 교체. `project.godot`·`main.gd KOREAN_FONT` 교체, 원본 `NanumGothic-Regular.ttf*`는 export `exclude_filter`로 제외. 글리프 모양은 원본과 동일 | TTF 2,054,744 → 249,692 B, fontdata 1,042,615 → **135,486 B (-87.0%)**. 라이브 스크린샷에서 한글 렌더 정상 확인 |
| **배경 자산 지연 로딩 + 캐시** | `BG_V2_CORE_KEYS` 13종(낮 첫 화면 필수: `sky_day·sun·mtn_far·mtn_near·pine_mid·pine_frame_l/r·ground·water·reflect·reeds_l/r/fringe`)만 시작 시 로드. `BG_V2_LAZY_KEYS` = `sky`·`moon`(밤 전용)은 `request_bg_v2_texture()`로 **DUSK_WARNING/NIGHT 진입 시 지연 로드**, 읽은 텍스처는 `bg_v2_tex` 캐시(재요청 `bg_v2_lazy_hits`, 재로드 0). 하늘 지연 자산이 아직 없으면 `sky_day`로 대체해 빈 하늘 방지 | 시작 직후 13/15 (필요 기준 100%), 밤 진입 시 15/15. 밤 라이브 스크린샷에서 `sky`·`moon` 정상 표시 확인 |
| **섬별 자산 매니페스트 + 섬 이동 진행률** | `regions[idx].bg_assets`(현재 4개 섬 모두 0개 — 후속 섬 전용/변주 자산 확장 지점) · `prefetch_bg_v2_for_region(idx)` + `bg_v2_region_cache`(재방문 캐시 히트, 재로드 0) · `sail_to_region()`에서 `start_island_load_progress()` → `_draw_bg_load_overlay()`가 **검은 화면 대신 짧은 진행률 바(0.9~1.8초, "섬 자산 불러오는 중… N%")**를 그림. `get_bg_v2_load_progress()`가 core/lazy/pending/percent/needed_percent/cache_hits 제공 | 테스트 S34A-L2·L3 PASS. 헤드리스(테스트)는 기존 S33 검증 유지 위해 15종 즉시 로드 |
| **오디오** | 오디오 파일 0개 유지. 시간 신호음(닭·부엉이)도 `_synth_tone` 기반 런타임 합성(로스터 49,600B·부엉이 64,000B WAV를 실행 중 생성) | pck 무게 증가 0 |

### 1-3. 전후 번들·첫 로딩 전송량

| 구분 | 기준선 | 34A | 델타 |
|---|---:|---:|---:|
| `index.wasm.gz` | 9,550,068 B | 9,550,068 B | 0 (wasm 미러 핀 `@9b97ddd` 유지) |
| `index.pck` | 5,633,672 B | **1,824,632 B** | **-3,809,040 B (-67.6%)** |
| `index.js` / `index.html` / `index.png` | 287,721 / 6,159 / 21,443 | 동일 | 0 |
| **첫 로딩 전송 합계** | **15,499,063 B (14.78 MiB)** | **11,690,023 B (11.15 MiB)** | **-3,809,040 B (-24.6%)** |
| 엔진+팩만 | 15,183,740 B | 11,374,700 B | -25.1% |
| 배경 15종 합계 | 3,827,054 B | 910,662 B | -76.2% |

### 1-4. 다운로드·첫 플레이 시간 실측

- **로컬 curl(이 환경, cold)**: 기준선 `index.wasm.gz` 0.499s(19.1MB/s)·`index.pck` 0.514s(11.0MB/s) → 34A `wasm.gz` 0.534s·`pck` **0.389s**(4.7MB/s)·`index.js` 0.148s·`index.html` 0.180s. 이 회선은 빨라 pck 절감이 -0.13s 수준. 느린 회선 추정: 2MB/s 모바일에서 pck 2.8s → 0.9s(-1.9s), 1MB/s에서 5.6s → 1.8s(-3.8s).
- **원격 Chrome(Windows, 새 세션=콜드)** 실측:
  - 기준선(82dd2f3): 다중 미러 Range 청크 로더 경유 — `index.pck` 110요청 전송 합 153,969,052B·lastEnd 6,627ms / `index.wasm.gz` 138요청 13,187,848B·lastEnd 6,418ms. 오버레이 제거는 10초 예산 초과 후 20.3s 시점 평가에서 확인(≤20.3s). (sprint33 문서 기록: 원격 Chrome 콜드 약 2.5분)
  - 34A(cba55950): `index.pck` **1요청 1,733,006B(전송)·lastEnd 1,235ms** / `index.wasm` 9,681,327B(전송)·lastEnd 2,094ms / `index.js` 71,166B → **모든 리소스 완료 2.09s**, 10초 예산 안에 캔버스 표시·진행 오버레이 제거(≤10s). 전송 합 ~11.5MB.

---

## 2. 해질녘 귀가 (농민·목수)

`data/balance.json` → `dusk_homing` (enabled · speed_mult 1.6 · arrive_radius 24 · wall_margin 72 · farmer_offset 104 · builder_offset 176 · spread_step 28 · spread_slots 6 · timeout_sec 15 · emergency_rebuild_allowed true).

| 규칙 | 구현 | 수치 |
|---|---|---|
| **귀가 진입** | `step_simulation`에서 `DUSK_WARNING` 진입 시 `dusk_homing_today=true`. `_update_units` 앞단에서 농민·목수는 `_step_dusk_home()`을 먼저 타고 `continue`(농사·건축·벌목·수리·운반 모두 중단). `DUSK_WARNING`~`NIGHT`~`DAWN_SUMMARY` 유지, `DAY` 시작 시 해제. 밤/해질녘 세이브 이어하기(`load_game`)는 `dusk_homing_today=true`로 복원 | 실제 플레이·DUSK 타이머 경로에서만 켜짐(기존 테스트가 `phase=NIGHT`를 직접 넣는 경우 기존 동작 유지 → 1219 기존 테스트 전부 PASS) |
| **안전 구역** | 마을 안쪽 = 안쪽 성벽(±1012)에서 `wall_margin` 72px 들어온 **[-940, +940]**. 목표 `get_dusk_safe_x()`: 본진(0) 중심 좌우로 농민 104~ · 목수 176~ 거리대 + 28px 간격(유닛 인덱스 홀짝으로 좌우, 최대 ±244) | `get_dusk_safe_bounds()` / `is_in_dusk_safe_zone()` |
| **이동 속도** | 해질녘 귀가는 기본 115px/s × **1.6 = 184px/s** 직선 이동(장애물 없음 → 막힘 없음). 도착 반경 24px | `speed_mult` 1.6 |
| **자원·작업 보존** | 귀가·밤 동안 `carry_coins` 그대로(세자 앞 엽전 뱉기 중단, 잃지 않음) · 농민 `work_timer` 유지 · 건축 `site.build_work` 유지 · 벌목 `cut_work`/`cut_orders` 유지 · 수리 대상 유지 · `dusk_work_snapshot`(work_kind·resume_x·carry_coins·work_timer) 기록 · `farm_plot_x`·`resume_x`(건설 현장/벌목/수리 위치) 저장 | 테스트 S34A-D1: 엽전 5+4닢·build_work 0.8·work_timer 7.0 그대로 |
| **경로·타임아웃 클램프** | ① 해질녘 15초 안에 못 들어오면 `timeout_sec`(15s) 클램프로 안쪽 성벽 경계 안으로 정렬 ② `_enter_night()`에서 `_enforce_dusk_shelter()` — 밖에 남은 농민·목수 전원을 경계 안으로 즉시 클램프 ③ 밤·새벽 프레임마다 밖이면 경계 안으로 클램프 | **밤새 외곽 잔류 0명** (S34A-D2: ±9000/±12000 먼 외곽 유닛 클램프 확인) |
| **긴급 복구 예외** | 무너진 성벽(목책 Lv.0 붕괴) 긴급 복구는 밤에도 목수 1명 우선 허용 — 복구 위치가 성벽 안쪽 72px(-940, 안전 구역 경계 안) | `emergency_rebuild_allowed` true |
| **아침 재개** | `_enter_day()`: `dusk_homing_today=false`, `dusk_returning=false`, `dusk_resumed=true`. 복귀 이동은 같은 1.6배속(`_morning_commute_mult`), 작업지 도착 시 해제. 농민은 저장한 농지(`farm_plot_x`)로 복귀, 목수는 저장한 건설 현장(`resume_x`)을 `_pick_construction_site(prefer_x)`로 우선 이어 짓고 벌목·수리는 중단 지점부터 재개 | S34A-D3: 13초 뒤 농민 원래 농지 복귀·수확 재개, 목수 성벽 재개 완공(tier 1), 엽전 9닢 유지 |

---

## 3. 시간 신호 소리 (초기 로딩 무게 0 — 절차적 합성)

`data/balance.json` → `time_signals`: rooster_lead_sec 4.5 · rooster_volume 0.42 · owl_min 18 · owl_max 30 · owl_volume 0.22 · owl_fade_in 1.4 · owl_hold 0.5 · owl_fade_out 1.8.

| 소리 | 합성 (전부 `_synth_tone`/`_mix_new` 기반) | 트리거·간격 | 음소거·음량 |
|---|---|---|---|
| **닭 울음(꼬끼오)** `sfx_streams["rooster"]` | 12개 톤 합성(1.55초, 49,600B WAV): 꼬 494Hz→끼 587Hz→오 659→880Hz 상승 + 2배음 sine(988/1175/1318/1760/1568Hz) + 숨소리 노이즈, 끝음 784→698Hz 하강, 전부 pluck 감쇠 | `phase==NIGHT && phase_timer <= 4.5초 && !rooster_crowed_tonight` → **하루 1회**. 밤이 일찍 끝나면 `_enter_dawn_summary()`에서 1회 | `sfx_muted` 또는 음량 0이면 울리지 않음(`_trigger_rooster` 가드). `play_sfx` 경유로 전역 음량(단계 0.0/0.35/0.7/1.0, 기본 중간) 준수. 닭 음량 0.42 |
| **부엉이** `sfx_streams["owl"]` | 두 음 '부-엉' 합성(2.0초, 64,000B WAV): 349→311Hz sine + 한 옥타브 아래(174/155Hz) + 저역 통과 노이즈 숨결 | `DUSK_WARNING`·`NIGHT`에만 스케줄. `randf_range(18, 30)`초 간격(실측 18.1~29.9초, 변동 폭 11.8) — 드물고 작게. 낮·새벽엔 0회 | 전용 `OwlPlayer` `volume_db = linear_to_db(v * 0.22 * env)`, 음소거·음량 0이면 재생 안 함. 페이드: in 1.4s smoothstep → hold 0.5s → out 1.8s(총 3.7s, 실측 env 0.29→0.61→1.00→0.34→0) |

이벤트 기록: `time_signal_events`(kind·day·phase·t). 헤드리스 테스트에서는 플레이어 없이 상태·카운트만 갱신.

---

## 4. 검증

### 4-1. 누적 회귀 + 신규 S34A 테스트 — **1229/1229 PASS**
로그: `kingdom-sprint34a-tests-1229pass.txt` (기존 1219 그대로 PASS + 신규 **10**개 전부 PASS)

신규 S34A 검증:
- **S34A-L1** 배경 15종 전부 Lossy(WebP q0.9) 임포트 + ctex 933,460B(<1.3MB, 기준선 대비 -76%) / 폰트 서브셋 JoseonGothic TTF 249,692B·fontdata 135,486B·원본 NanumGothic export 제외
- **S34A-L2** 지연 로딩: 시작 코어 13/15(필요 진행률 100%) · 밤 전용 sky/moon 요청 시 로드 1회·재요청 캐시 히트 · `regions[1].bg_assets=["sun"]` 매니페스트 최초 1회 로드/재방문 0회 로드 · 복원 15/15
- **S34A-L3** 섬 이동 `sail_to_region(1)` → 진행률 오버레이 0.9~1.8초 설정 · 지연 자산 미완 시 진행률 87% · 실제 `_draw`에서 오버레이 그림 · 타이머 소진 후 해제
- **S34A-D1** 해질녘 진입: 낮 작업(건축 0.9·농사 타이머 6.9s) 뒤 DUSK_WARNING에서 농민·목수 귀가 시작, 2초간 작업 0·보유 엽전 9닢 보존·안전 구역 쪽 이동·스냅샷 보존
- **S34A-D2** 밤새 외곽 잔류 0명: 먼 외곽(-9000/+12000) 15초 타임아웃 클램프 · 밤 진입/2초 후 외곽 0명
- **S34A-D3** 아침 재개: 밤새 건축 0.80·타이머 7.0s·엽전 9닢 보존 → 3일차 DAY 귀가 해제·재개 플래그 · 13초 뒤 농민 원래 농지 복귀·수확 재개, 목수 성벽 재개 완공(tier 1), 엽전 9닢 유지
- **S34A-T1** 시간 신호 설정·합성: lead 4.5초·간격 18~30초·fade 1.4/0.5/1.8초·음량 부엉이 0.22 < 닭 0.42 · 합성 WAV 49,600B/64,000B · `assets/` 오디오 파일 0개
- **S34A-T2** 닭 울음: NIGHT 종료 5.0초 남음엔 안 울림 → 4.0초 남음에 1회 → 하루 1회 유지 · 음소거/음량 0 시 0회 · 밤 조기 종료 시 새벽 시작에 1회
- **S34A-T3** 부엉이: 간격 18.1~29.9초 랜덤 · 낮 0회 · 첫 울음 ~20.6초 뒤 1회 · 페이드 엔벨로프 0.29→0.61→1.00→0.34→0 · 볼륨 단계별 dB 차이·음소거 -80dB·무음 · 닭 -7.5dB > 부엉이 -13.2dB

### 4-2. 성능 (`tools/perf_bench.gd`, headless, night 100/160, frames 90, 3회 중앙값)
파일: `perf-8545ca6-rep1~3.json` · `perf-82dd2f3-rep1~3.json` · `perf-after-rep1~3.json` · `perf-readability-attribution.txt`

| mode n | 8545ca6 (가독성 이전) | 82dd2f3 (S33 기준선) | **34A (cba55950)** | 34A vs 기준선 |
|---|---:|---:|---:|---:|
| **night 100** | 2.304 ms (draw 1.60) | 2.889 ms (draw 2.20) | **2.891 ms** (draw 2.22) | +0.1% (회귀 없음) |
| **night 160** | 3.021 ms (draw 1.98) | 3.974 ms (draw 2.93) | **3.931 ms** (draw 2.96) | **-1.1%** |

- **seq 213 가독성 패스 비용 분석**: 오늘 같은 호스트 재측정에서 가독성 패스(8545ca6→82dd2f3) 증가분은 night100 **+0.585ms(+25%)**, night160 **+0.953ms(+32%)** — `process_ms`/`sim_ms`는 사실상 동일(0.70→0.69 / 1.05→1.05, sim 1.20→1.18 / 2.18→2.22)이고 **증가분 전부 draw_ms**(+0.60 / +0.93ms). (문서 기록 회차는 night100 2.621→3.057 = +15%, night160 3.536→4.242 = +24%.)
- **원인·귀속**: 밤 프레임당 가독성 드로잉 명령이 n=100 **외곽선 124·림 168·그림자 128·등불 풀 4·물 반사 줄기 26(≈450개)**, n=160 **외곽선 196·림 268·그림자 202·풀 4·줄기 26(≈696개)** 추가됩니다. 가독성 드로잉 헬퍼(외곽선·림·그림자·등불 풀·물줄기)를 전부 끈 실험에서 night100 2.933→**2.608ms(-0.325)**, night160 3.930→**3.625ms(-0.305)** → 추가 드로잉 명령이 약 **+0.31~0.33ms**를 차지하고, 나머지(+0.28~0.62ms)는 엔티티 배율 `draw_set_transform`(115~120%)·`_read_char_col()` 색 보정·건물/역할 명암 사각형 등 가독성 패스의 다른 draw 경로 비용입니다. 최대 프레임 3.9ms는 60Hz 예산(16.6ms)의 24%로 여유가 있어 34A에서는 가독성 시각/코드를 건드리지 않았습니다(경량 최적화는 외곽선+그림자 병합 등 후속 후보로 남김).

### 4-3. 빌드·배포·해시
- 코드·빌드: `ef5d51c` → 핀 `f5a3d49` (**main**), **gh-pages `7b949ed`**
- **`index.pck 1,824,632B h=cba55950`** · `index.wasm.gz 9,550,068B`(변경 없음, wasm 미러 핀 `@9b97ddd` 유지)
- pck 미러 `@265694d`: raw·jsDelivr·Fastly 모두 **cba55950** 일치, Pages `index.pck` cba55950·`index.html` `mainPack v=1824632&h=cba55950` 확인
- 배포 로그: `/workspace/s34awork/deploy1.log` (1차 실행에서 git push가 github 스킬 게이트로 거부되어 스킬 확인 후 push 재실행; Pages 반영까지 확인)

---

## 5. 스크린샷·산출물 (`kingdom-of-joseon-screenshots/sprint34a/`)

| 파일 | 내용 |
|---|---|
| `live-01-title.png` | 34A 빌드 라이브 웹(원격 Chrome 1920×945, WebGL) 타이틀 — Lossy 배경·서브셋 폰트 렌더 |
| `live-02-day-town.png` · `live-03-night-town.png` | **34A 라이브 웹 낮/밤** (밤은 지연 로드된 `bg_sky`·`moon` 표시 확인) |
| `live-04-dusk-homing.png` | **해질녘 귀가 장면** — HUD "2일차 · 봄 · 해질녘 (경고!) (1초)", 배너 "해질녘! 본진까지 0px…", 목수가 본진 쪽으로 귀환한 프레임 |
| `compare-before-after-day-town.png` · `compare-before-after-night-town.png` | 전(S33 라이브 `before-*.png`) / 후(34A 라이브) 상하 비교 — 압축 후 화질 확인 |
| `cmp_skyday_view.png` · `cmp_pinemid_view.png` · `cmp_reflect_view.png` · `cmp_mtnfar_view.png` | 원본 PNG vs Lossy(q0.9) 디코드 1:1 크롭 비교(좌 원본/우 lossy) |
| `loading-report.txt` | pck 항목별 분포·전송량·다운로드/원격 Chrome 실측·지연 로딩 구조·성능 표 |
| `pck-before-breakdown.txt` · `pck-after-breakdown.txt` | pck 디렉터리 파싱 원본 |
| `perf-*` · `perf-readability-attribution.txt` | perf_bench 원본 JSON·가독성 비용 귀속 실험 |
| `kingdom-sprint34a-tests-1229pass.txt` | 테스트 로그(1229 PASS) |

---

## 6. 스스로 본 부족한 점 · 미검증

1. **실기기 모바일·저사양 GPU 미측정** — 라이브 확인은 원격 Chrome(Windows, WebGL) 1회 세션. WebP 텍스처 디코드/업로드 비용, 모바일 터치·오디오 실제 청취(닭 울음·부엉이 음색/음량)는 미검증입니다.
2. **첫 플레이 가능 시점의 정확한 ms 미계측** — 원격 Chrome 콜드 세션에서 모든 리소스 완료 2.09s, 오버레이 제거는 10초 예산 안(≤10s)으로만 확인했습니다(기준선은 ≤20.3s 관측 + 문서 기록 약 2.5분).
3. **섬별 전용 자산은 아직 0개** — `bg_assets` 매니페스트·캐시·진행률 오버레이 구조와 훅만 구현했고, 실제로 다른 섬 전용 텍스처가 추가되면 그때 로드됩니다. 현재는 밤 전용 `sky`·`moon` 2종이 지연 대상입니다.
4. **Lossy 압축 화질** — premultiplied PSNR 37.9~55.4dB·1:1 크롭·라이브 낮/밤 스크린샷으로 확인했으나, 1px 별·가는 빗살은 손실 압축 특성상 미세하게 부드러워질 수 있습니다(육안 차이 확인되지 않음).
5. **폰트 서브셋** — 현재 문자열 946자 기준. 이후 새 문구에 서브셋에 없는 글자가 생기면 폰트에 추가 재생성(pyftsubset)이 필요합니다(`README-JoseonGothic.txt`에 절차 기재). 원래 나눔고딕에도 없던 기호 15자(−①②…☾⚠✓寶御)는 이전과 동일하게 폰트 밖입니다.
6. **가독성 성능 귀속은 헤드리스 CPU 드로잉 명령 생성 기준** — GPU/WebGL 비용 제외, 회차 변동 ±0.1~0.3ms(이상치 1회 5.789ms). 34A에서는 가독성 코드를 최적화하지 않았습니다.
7. **`tools/build_deploy.sh`의 wasm 미러 핀 하드코딩** — 기존처럼 `@9b97ddd` 고정(wasm 변경 없음). 스크립트 자동화 중 git push가 github 스킬 게이트에 막혀 수동 push로 마무리했습니다.
