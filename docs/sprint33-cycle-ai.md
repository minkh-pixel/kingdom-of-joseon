# 킹덤오브조선 — Sprint 33 (2/2): 낮 140초·밤 70초 확정 + 귀문 공략 AI 개선

기준선: 디자인 v2 1단계 `main bd39912` / `gh-pages 639e82c` (`index.pck 5,758,792B` `h=9a8347ea`, 누적 **1191/1191 PASS**).
이번 작업: `뮤즈8188 seq 200` — 주인님 플레이테스트 피드백(1:1 seq 129) 반영.
디자인 v2 1단계 배경(`assets/bg/*.png`, `_draw_bg_v2_*`)은 건드리지 않았고, 최종전 화약 수레·35번·B/C/E/D 확장·'나중에 만들 기능'도 포함하지 않았습니다.

> 산출물: 코드 `78e3cec` · 웹 빌드 `a4c278c` · pck 미러 핀 `463646a` → `main 463646a`, `gh-pages 0f7163f` (pinned ancestor `4bb557b`)
> `index.pck 5,767,448B` `h=d4abd227` · `index.wasm.gz 9,550,068B`(변경 없음) · 누적 **1206/1206 PASS**
> 검증 스크린샷·로그·성능: `/workspace/kingdom-of-joseon-screenshots/sprint33-cycle-ai/`

---

## 1. 낮/밤 길이 확정

| 항목 | 이전 (S20) | **확정 (S33)** | 비고 |
|---|---|---|---|
| `cycle.day_duration_sec` | 90.0 | **140.0** | 낮 시작 `phase_timer = 140` |
| `cycle.dusk_warning_sec` | 15.0 | **15.0** | 낮 길이에 **포함** (마지막 15초) |
| `cycle.night_duration_sec` | 75.0 | **70.0** | 밤 시작 `phase_timer = 70` |
| `cycle.dawn_summary_sec` | 4.0 | 4.0 | 새벽 정산 4초 |
| 총 주기 | 169초 | **214초** | 휴식일(붉은 달 다음 날) 낮 +20초 → 160초 |

- **해질녘 경고 포함 관계 유지**: `DAY` 타이머 140초가 흐르는 동안 `phase_timer <= dusk_warning_sec(15)`이 되면(낮 시작 후 **125초 경과**) `DUSK_WARNING`으로 전환되고, 같은 타이머가 0이 될 때까지 **15초** 경고 후 `NIGHT`(타이머 70초)로 넘어갑니다. 즉 **낮 140초 = 일반 낮 125초 + 해질녘 경고 15초**.
- 하드코딩 기본값 동기화: `scripts/main.gd`의 `day_duration := 120.0 / dusk_warning_sec := 10.0 / night_duration := 90.0` → **`140.0 / 15.0 / 70.0`** (`dawn_summary_sec := 4.0`). `balance.json` 로드값이 우선이며 기본값도 같은 값으로 맞췄습니다.
- HUD·안내 문구: 상단 HUD·개발자 오버레이·월드맵 머리말 모두 `phase_timer`를 그대로 표시하므로 별도 하드코딩 문구가 없었습니다(라이브에서 `낮 (140초)`, `밤 (70초)` 표시 확인 — 스크린샷 01·05).
- 파급(의도된 변경): 낮이 90→140초로 길어져 낮 기준 하루 수입이 변합니다 — 농장 1칸 4.5→7.0, 사냥터 1곳 10→15.6, 보부상은 주기 117.2초라 낮+밤(210초)에 최대 2회(+14). 기존 S20-2/S20-3/S21-6/S23-1 단언 8개를 새 값으로 갱신했습니다(§4).

## 2. 귀문 공략 AI 개선 (`officer.*`, `squad.*`)

### 2-1. 새 상수 (`data/balance.json`)

| 키 | 값 | 의미 |
|---|---|---|
| `officer.gate_engage_radius` | **150.0** | 무관이 자기 공략 자리 기준으로 도깨비를 먼저 교전하는 반경 (수비 도깨비 `role=gate_guard` 포함) |
| `officer.gate_chase_limit` | **120.0** | 도깨비를 쫓아 자기 자리에서 벗어날 수 있는 최대 거리(복귀 한계, 귀문 중심 12px 안으로는 안 들어감) |
| `officer.gate_rally_distance` | **150.0** | 귀문 중심에서 집결 지점까지 거리 — 여기서 전원이 대열을 갖춘 뒤에만 돌입 |
| `officer.gate_stand_offset` | **36.0** | 선두(0번) 공격 자리(귀문 중심에서 거리). 창 사거리 96px 안 |
| `officer.gate_slot_spacing` | **28.0** | 공격 대열 간격 **상한**. 실제 간격 = `min(28, (96-36)/(인원-1))` → 2~3명 28 · 4명 20 · 5명 15 · 6명 12 (6명까지 전원 사거리 96 이내) |
| `officer.gate_column_spacing` | **28.0** | 행군 대열 간격(선두 기준 0·28·56…) |
| `officer.gate_form_tolerance` | **6.0** | 대열 정렬 허용 오차(px) |
| `officer.gate_min_gate_dist` | **12.0** | 귀문 중심 최소 접근 거리(귀문을 넘지 않음) |
| `squad.archer_rear_offset` | **44.0** | 궁병 후열 자리 = 무관 대열 맨 뒤에서 44px 뒤 |
| `squad.archer_rear_spacing` | **22.0** | 후열 궁병끼리 간격 |
| `squad.archers_per_officer` / `archers_max` | 1 / 2 (유지) | 아래 공식으로 무관 수 초과 방지 |

### 2-2. 무관 공격 우선순위 (①)

- 귀문 공략 중 무관은 매 프레임 자기 자리(공략 자리) 기준 `gate_engage_radius 150px` 안의 도깨비를 먼저 찾습니다(`_find_closest_gate_threat`: 날것·회유·어보 운반 제외, **수비 도깨비 포함**).
- 대상이 있으면 `officer_mode = "gate_fight"`: 대상 쪽으로 이동하되 `clamp(대상 x, 자리±gate_chase_limit 120)`로 제한하고, 귀문 중심 12px 안으로는 파고들지 않습니다. 창 사거리 96px 안이면 기존과 같은 창 찌르기(피해 4.0·쿨 0.9초·넉백 20px·찌르기 연출)로 공격합니다.
- 처치하면 다음 위협 또는 자기 대열 자리로 복귀해 귀문을 다시 공격합니다(`officer_mode = "gate"`). 150px 밖의 도깨비는 다가오지 않는 한 무시하며, 도망가는 도깨비를 쫓아 최대 120px 이상 이탈하지 않습니다.
- 검증 S33-6: 귀문 앞 수비 도깨비를 1.1초에 먼저 처치(그동안 귀문 HP 300 유지, 무관 HP 4.5/8 생존) → `gate` 복귀 후 귀문 HP 300→296. 700px 밖 도깨비 HP 50 유지, 자리 이탈 최대 30.5px(≤120).

### 2-3. 무관 집결 이동 (②)

- 공략 명령(`command_squad_attack_small_gate` / `command_squad_attack_portal`) 때 대열 상태를 초기화하고, 귀문에 가까운 순으로 슬롯(0=선두)을 배정합니다(무관이 쓰러지거나 되살아나 인원이 바뀌면 그 시점 거리순으로 재배정).
- **공유 선두 거리(`gate_march_front_d`)**: 프레임마다 전원이 `선두 목표 + 슬롯×대열 간격` 자리에서 `gate_form_tolerance 6px` 안에 들어와 있을 때만 선두가 `officer.speed 135px/s`로 전진합니다. 뒤처진 무관이 있으면 앞선 무관은 그 자리에 서서 기다립니다(속도 맞춤).
- **집결 지점**: 선두가 `gate_rally_distance 150px`에 닿으면 멈춰 전원이 대열 자리(150·178·206…)에 모일 때까지 대기하고, 다 모이면 `gate_march_stage = "assault"`로 함께 36px 자리까지 돌입합니다(먼저 도착한 무관이 혼자 돌입하지 않음).
- 새 `officer_mode`: `"gate_move"`(집결 행군) → `"gate"`(돌입·귀문 공격) / `"gate_fight"`(도깨비 우선 교전).
- 검증 S33-7: 2200/2600/2900px에서 출발 → 0.5초 동안 선두 이동 0.0px(대기)·뒤 2명 68/68px 전진, 대열 형성 후 행군 간격 오차 0.00px·벌어짐 56px(2×28), 첫 무관이 사거리(96px)에 든 순간 벌어짐 56px(2×28) → 0.5초 안에 3명 전원 사거리 진입(20.4초≈첫 진입 19.9초).

### 2-4. 궁병 동행 (③)

- **편성 공식**: `k = min(활성 무관 수 × archers_per_officer(1), archers_max(2), 보유 궁수 수, 활성 무관 수)` — 쓰러진 무관은 세지 않으며 **궁수가 무관 수를 넘지 않습니다**. 지원 궁수는 기존처럼 궁수 순번 뒤쪽부터 뽑고 나머지는 본진 방어 슬롯 유지.
- **후열 자리**: 무관 대열 맨 뒤(선두 + (인원-1)×간격) + `archer_rear_offset 44px` + 후열 순번×`archer_rear_spacing 22px`. 동행 중 이동 속도는 `max(궁수 속도 115, officer.speed 135)`로 무관 대열을 따라갑니다.
- **엄호 사격**: 궁수 사거리 안에 도깨비(수비 도깨비 포함)가 있으면 그 도깨비를 먼저 사격(`_archer_shoot_target` + 화살 궤적)하고, 위협이 없으면 기존처럼 귀문에 지원 사격합니다.
- **함께 후퇴**: 활성 무관이 0명(전멸)이거나 공략 명령이 끝나면(귀문 파괴·밤 전환 등) 파티가 해산(`active=false`, `support_count=0`)되어 궁수 전원이 `get_archer_defense_plan`의 본진 방어 슬롯으로 복귀합니다.
- 검증 S33-8: 무관 1·궁수 3→지원 1, 무관 2·궁수 4→2, 무관 5·궁수 4→2(상한). 후열 간격 실측 44/66px(오프셋 44·후열 간격 22), 행군 내내 무관보다 뒤(최소 44px). 도깨비가 있으면 화살 궤적 x2≠귀문으로 엄호 사격(귀문 HP 400 유지 → 처치 후 감소). 무관 2명 전멸 → 파티 해산·궁수 2명이 귀문 앞에서 본진 방어 슬롯(-942 / +942)으로 복귀.

### 2-5. 구현 메모 (`scripts/main.gd`)

- 추가 함수: `_reset_gate_march_state`, `_gate_party_target`, `_find_closest_gate_threat`, `_refresh_gate_assault_plan`, `_update_officer_gate_assault` (기존 `_update_archer_gate_attack` 확장). `_update_units`에서 프레임마다 `get_gate_attack_party()` 직후 대열 계획을 한 번 계산합니다.
- 상태: 모듈 변수 `gate_march_valid/key/alive_key/front_d/stage`, `_gate_plan`; 유닛 필드 `gate_slot`. `_init_world`·명령 함수·파티 해산 시 초기화.
- 기존 `_get_debug_status_text`·저장/불러오기·디버그 데모(`.` 귀문 합동 공략)는 그대로 호환됩니다.

## 3. 변경 파일

- `data/balance.json` — cycle 140/70, officer 게이트 상수 8종, squad 궁병 후열 상수 2종 + note
- `scripts/main.gd` — 기본값 동기화, 게이트 대열/교전/궁병 동행 AI (328줄 변경)
- `scripts/tests/test_core_loop.gd` — S33-5~9 신규 15개 + 기존 단언 8개 갱신
- `build/web/index.html`, `build/web/index.pck` — 웹 빌드

## 4. 검증

- 헤드리스 회귀: `/workspace/tools/godot/godot4 --headless --path . --script res://scripts/tests/test_core_loop.gd` → **PASS 1206/1206** (기존 1191 + 신규 15). 로그: `kingdom-sprint33-cycle-ai-tests-1206pass.txt`
- 신규(S33-5~9): ④ 타이머(낮 140 = 125초 뒤 해질녘 경고 + 15초 뒤 밤, 밤 70초 정확) / ① 도깨비 우선 교전·복귀·이탈 제한 / ② 집결 이동·대기·간격·동시 돌입 / ③ 궁병 수 공식·후열·엄호 사격·전멸 후 복귀 / AI 상수.
- 기존 단언 갱신 8개(모두 낮/밤 길이 변경에 따른 값): v0 낮 140·밤 70(2), S20-2 보부상 주기·하루 수입 비교(2), S20-3 길이·왕복 편도 거리(2), S21-6 길이 줄(1), S23-1 4일차 거대 도깨비 시점(51.6%→48.1%, 도착 65→60초)(1). S26-5는 문구만 보강(조건 동일).
- 기존 공략 테스트 유지: S17(작은 귀문 11.1초 파괴) · S26-4(합동 3.9초 파괴, 파괴 후 궁수 재균형) · S27-2(담당 성벽 기록 유지) · S28-4(공략 중 쓰러짐·현장 부활) · S5(큰 귀문 파괴) 모두 PASS.

### 성능 (`tools/perf_bench.gd`, headless, counts 100/160, frames 90, sim 240)

동일 시간대에 기준선(`bd39912`)과 이번 빌드를 교차 실행한 중앙값(5회/8회):

| 케이스 | 기준선(지금 재측정) frame_ms | 이번 빌드 frame_ms | 저장된 S33-1단계 기준선 |
|---|---|---|---|
| night 100 | 2.531 | **2.385** | 2.288 |
| night 160 | 3.246 | **3.279** | 3.124 |
| day 100 | 1.681 | 1.683 | 1.581 |
| day 160 | 2.198 | 2.192 | 2.111 |

- 같은 부하에서 측정한 기준선 대비 night 100 -5.8% · night 160 +1.0%(노이즈 범위, sim_ms는 2.397→2.333), day 동등 → **회귀 없음**. 저장된 1단계 수치와의 차이는 호스트 부하 변동(그리기 코드 미변경인데 draw_ms가 함께 상승).
- 파일: `perf-after-cycle-ai-rep1~8.*`, `perf-before-baseline-now-rep1~5.*`

## 5. 배포

- `main 463646a` (코드 `78e3cec` → 웹 빌드 `a4c278c` → pck 미러 핀 `463646a`), `gh-pages 0f7163f`
- `index.pck 5,767,448B` `h=d4abd227` (pinned ancestor `4bb557b`)
- 해시 일치: Pages `d4abd227` · raw(4bb557b/0f7163f) `d4abd227` · jsDelivr@4bb557b `d4abd227` · fastly@4bb557b `d4abd227`
- 라이브: https://minkh-pixel.github.io/kingdom-of-joseon/

## 6. 스크린샷 (`sprint33-cycle-ai/`)

| 파일 | 내용 |
|---|---|
| `s33cycle-live-01-day-140s.png` | 라이브 낮 시작 — HUD `1일차 · 봄 · 낮 (136초)`, 개발자 오버레이 `낮 (136초)` (시작 4초 뒤 — 140초 타이머) |
| `s33cycle-live-04-gate-hp-179.png` | `.` 귀문 합동 공략 직후 — 무관 2명 28px 간격 공격 대열 · 후열 궁수 2명 · 귀문 HP 179/200 · 무관 HP 5/8(수비 도깨비 교전을 치른 뒤) |
| `s33cycle-live-03-gate-attack-formation.png` | 공략 배너(`무관 2 · 궁수 지원 2 (본진 방어 궁수 서1·동1 유지)`)와 대열 — 무관 8/8 2명 간격 28 · 활잡이 2명 후열 · `2일차 · 낮 (133초)` |
| `s33cycle-live-02-night-70s-formation.png` | 라이브 밤 — HUD `밤 (도깨비 습격) (66초)`·오버레이 `밤 (66초)` (70초 타이머) · 귀문 공격 대열·후열 궁수 화살·무관 HP 7/8·5/8 |

## 7. 미검증 한계

- 라이브에서 수비 도깨비와의 `gate_fight` 장면은 첫 귀문 조우 도깨비가 1~2대에 처치되어 순간 포착하지 못했습니다(무관 HP 5/8로 교전 흔적은 확인 · 같은 장면을 헤드리스 S33-6 테스트로 수치 검증: 1.1초 처치·귀문 무손상·HP 4.5 생존·이탈 30.5px).
- 2명 초과 무관(4~6명)의 좁아진 공격 간격(20/15/12px)은 공식·테스트(S33-9)로만 확인했고 라이브 시각 확인은 2명 기준입니다.
- 실기기 터치·모바일 GPU 프레임·오디오 청취, 140초 낮 전체를 사람 손으로 완주하는 체감 밸런스(농장·사냥 하루 수입 증가)는 미검증입니다.
