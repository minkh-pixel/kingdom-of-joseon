# Sprint 34D — 캐릭터 시트 v1 소수정 3종 (세자 기마 · 도깨비 무기/눈 발광 · 활잡이 이름표) + 섬별 변주·히든 gap 표

작업 근거: Pachat `킹덤오브조선` `seq 223`(뮤즈8188 검수) · 기준선 `a7bf971` (Sprint 34 시트 v1) · 2027-01-02
새 디자인 없음 — `assets/chars_v1_sheet/chars_sheet_v1_atlas.png`(512×256, Lossy q0.9)와 `data/chars_sheet_v1.json`은 **그대로** 두고 아래 3가지만 소수정.

## 1. 세자 기마 조정 (`_draw_crown_prince_and_mount`, 시트 경로만 · 코드 드로잉 폴백은 그대로)
- 세자 스프라이트 발밑 기준선을 `gy - 9` → **`gy - 28`(`PRINCE_RIDER_BASE_OFFSET`)**: 19px 상향. 안장 윗선(`gy - 30 - bob*0.2`, `PRINCE_SADDLE_TOP_OFFSET=30`)에 **2px 겹쳐 앉아**(`seat_gap = rider_gy - saddle_top = 2.0`, 0~3 허용) 말 몸통·다리·안장이 다 보인다. 말 몸통 윗선(gy-26)과 세자 발밑(gy-28) 사이 여유 2px → 도포 자락이 몸통을 덮지 않음.
- **안장 접촉선**: 안장 윗선에 24×2px 어두운 접촉 그림자(`prince_seat_line` 계측) 추가, 안장(붉은 띠+금테) 위에 부츠가 닿아 떠 보이지 않게.
- 배치 계산은 `get_prince_mount_layout(gy, bob)` 한 곳으로 모음(테스트·HUD 겹침 검증용). 올라간 세자 머리에 맞춰 이름표(`name_y = rider_gy - rider_h - 6`)·기력 바(`name_y - 22`)·속도 핍(`name_y - 28`)·지침 라벨(`name_y - 40`)·부적 오라/어보/땀방울을 위로 재배치 → **세로 겹침 없음**(기력 바 바닥 ≤ 이름표 박스 상단 등).
- 횃불: 공용 `get_prince_torch_hand_pos()` 값은 그대로 두고 `_draw_prince_torch(offset)`에 시트 경로만 `(0, -7)` 보정(`PRINCE_TORCH_RIDER_OFFSET_Y`). 어보·부적 오라·기력 바·속도 핍·피격 밝기 보정 유지.

## 2. 도깨비 위협 구분 실루엣 + 약한 보라 눈 발광 (`_draw_dokkaebi`, 시트 경로)
- `_draw_dokkaebi_code`의 무기 분기를 `get_dokkaebi_weapon_kind(variant)`로 1:1 그대로 사용:
  | 변형 | 무기 | 근거(`_draw_dokkaebi_code`) |
  |---|---|---|
  | swift(잡귀) | 쌍단도(양손 칼날 2자루) | `if variant == "swift"` → 좌우 8×3 칼날 |
  | brute(거대) | 큰 몽둥이 | `elif variant == "brute"` → `club_w + 4`, `h*0.62` |
  | normal · weak · 꽝(`from_peddler`) | 몽둥이 | `else` 기본 가지 (weak도 `else`로 들어감) |
  | thief(어보도둑) · flyer(날도깨비) | 없음 | 둘 다 무기 분기 전에 return |
- 시트 스프라이트는 유지하고 **스프라이트 손 픽셀**(앞손 50,62 · 뒷손 8,79)에 `_sheet_point()`로 붙임(회전·반전·스케일·바운스 동일 변환). 톤: 어두운 먹빛/남보라(`ink 0.20,0.17,0.31`, 하이라이트 `0.46,0.40,0.64`, 은보라 못 `0.62,0.57,0.82`) — 과한 원색·검은 박스 없음. 몽둥이 = 머리 사각+손잡이 사각(거대는 더 길고 굵게), 쌍단도 = 양손에서 바깥으로 뻗은 가는 강철빛 선+등선.
- **약한 보라 눈 발광**: 원화 도깨비 두 눈 픽셀(45.5,20.5 · 49.5,21.5)을 잇는 짧은 보라 글로우 1줄(반경≈`max(3.2, dh*0.098)`, alpha 0.30±0.08 맥동). 날도깨비(flyer)도 같은 원화 얼굴이라 적용. 원화 눈 자체가 밝은 보라라 중심점은 얹지 않음.
- 돌진 예고 링·느낌표·잔상·경직 별·체력 바·뇌물 표시·어보도둑 복면 띠/자루·날도깨비 날개는 유지. (swift의 붉은 두건 자락은 무기가 아니라 이번 범위 밖 — 미복원.)

## 3. 활잡이 이름표 겹침 제거 (21px 대열)
- `_draw_nameplate()`에 이번 프레임 실제로 그린 이름표 목록 `read_frame_nameplates`(라벨·rect) 기록. 라벨이 `활잡이`이고 이미 그린 `활잡이` 이름표 rect와 겹치면 **중복 숨김**(`nameplate_overlap_skip` 계측). 21px 간격 < 이름표 폭 49px이라 같은 쪽 대열에서 대표 1개만 남고 겹침 0. (서·동 성벽은 1800px+ 떨어져 각 1개.)
- 일반 이름표 규칙(`_play_nameplate_allowed`: 세자 근처 480px·최대 12개·개발용 라벨 제외)은 그대로. 활잡이 이름표 폰트/위치/색 변경 없음.
- 자동 테스트 S34D-3: 4·5·6명 × 서/동(디버그 모드=전원 허용) + 플레이 모드(왕 서벽)에서 `read_frame_nameplates`의 `활잡이` rect 쌍 겹침 0, 쪽당 1개만 표시, 중복 숨김 9회 확인.

## 4. 섬별 변주·히든 이벤트 gap 표 (구현 금지 · 조사만)
- 산출물: `/workspace/kingdom-of-joseon-screenshots/sprint34d/island-hidden-gap.md`
- 요약: 4섬(유배도·더 큰 섬·강화도·한양 본토) + 한강 뱃길(route). **구현** = 적 난이도(portal_hp 60/90/120/160 · dokkaebi_hp_mult 1/1.35/1.7/2.1 · wave_mult 1/1.15/1.3/1.5 · enemy_profile) · 맵 배율(poi_scale 1.0/1.4/1.15/1.0, 6500px 밖만 확장) · 랜드마크 4종 · 섬 옥 획득처·섬 고유 이벤트 2곳(보상·그림) · 히든피스 3곳/섬(조합 다름) · 탈것 지대(섬별). **부분/없음** = 섬별 배경·색감(`sky_day_*`·`ground`·`mtn_*`·`bg_profile.*`·`_draw_island_bg_layer`는 배경 v2가 켜지면 `if not _bg_v2_on()` 분기라 실제로 안 보임, `_bg_v2_grade`는 phase/계절만) · `unlock_features`/`mount_unlock`/`bg_profile.skyline`/`event_note`/`world_map.island_desc` 미사용 · 이야기 조각은 저장만 되고 열람 UI 없음 · 섬별 목표·보스·엔딩 없음 · 한강 뱃길은 4.5초 연출+플래그뿐(미니 스테이지 없음). **히든 3종 후보**(전부 미구현 제안) = A 이야기 조각 수집·열람, B 조건부 숨은 조우(NPC·1회성 사건), C 조건부 숨겨진 장소(비밀 귀문·숨은 유적).

## 5. 검증
- **누적 회귀 1241/1241 PASS** (기존 1238개 단언 수정 없이 그대로 + 신규 **S34D-1~3**). 로그: `sprint34d/tests-pass.txt`
  - S34D-1: 발밑 19px 상향(gy-9→gy-28) · 안장 접촉 2.0px · 말 몸통 윗선 여유 2.0px · HUD 세로 겹침 없음 · 실제 프레임 prince 1·접촉선 1
  - S34D-2: 매핑 normal/weak/brute=club · swift=daggers · thief/flyer="" · 실제 프레임 몽둥이 3 · 쌍단도 1 · 눈 발광 6 · 스프라이트 6
  - S34D-3: 간격 21px < 이름표 폭 49px · 4~6명 대열 겹침 쌍 0 · 중복 숨김 9회 · 플레이 모드(왕 서벽) 활잡이 이름표 1개·겹침 0
- 성능 `tools/perf_bench.gd` night 100/160 · 3회 중앙값(`a7bf971` 대비, `main.gd`만 교체 교차 측정):
  | | before | after | 델타 |
  |---|---:|---:|---:|
  | night 100 draw_ms | 2.232 | 2.525 | +0.293 (+13.1%) |
  | night 100 frame_ms | 2.895 | 3.184 | +0.289 (+10.0%) |
  | night 160 draw_ms | 3.036 | 3.523 | +0.487 (+16.0%) |
  | night 160 frame_ms | 3.966 | 4.456 | +0.490 (+12.4%) |
  - 원인: 화면 안 도깨비(≈48/77마리)마다 눈 글로우 1 + 무기 4~6 드로우콜 추가(헤드리스 더미 렌더러 기준 드로우 기록 비용). 1차 구현(폴리곤·원 13콜) +0.7~1.2ms → 사각형·선 위주로 축소(눈 1줄, 몽둥이 사각 2+하이라이트 1+못 2, 칼날 선 2)해 +0.3~0.5ms로 줄임. frame_ms 3.2~4.5ms로 60fps 예산(16.7ms) 안. bench 파일: `sprint34d/perf-{before,after}-rep{1..3}.{json,txt}`

## 6. 산출물 (`/workspace/kingdom-of-joseon-screenshots/sprint34d/`)
- 세자 기마: `after-prince-mount-day.png` · `after-prince-mount-night.png`(1.9× 확대) · `after-lineup-day.png` · `after-lineup-night.png` · `zoom-prince-mount-{day,night}.png`
- 도깨비 변형: `after-dokkaebi-variants-night.png` · `after-dokkaebi-variants-day.png`(거대·어보도둑·약한·일반·잡귀·날도깨비) · `zoom-dokkaebi-variants-{day,night}.png`
- 활잡이 21px 대열(6명, 서3·동3): `after-archers-21px-day.png` · `after-archers-21px-night.png` · `after-archers-21px-east-day.png` · `zoom-archers-21px-{day,night}.png`
- 모바일 640×360: `mobile-640-lineup-day.png` · `mobile-640-lineup-night.png` · `mobile-640-lineup-strip.png`
- `tests-pass.txt` · `perf-*` · `capture_after.log` · `capture_mobile.log` · `island-hidden-gap.md` · `deploy.log` · `pck-probe.txt` · `live-01-title.png`(라이브 원격 브라우저 타이틀)
- 재현 스크립트: `/workspace/s34dwork/capture34d.gd`(Xvfb+llvmpipe GL 렌더, 원격 브라우저 미사용) · `patch_main.py`/`patch_test.py`

## 7. 배포 / 해시 (2027-01-02)
- 라이브: https://minkh-pixel.github.io/kingdom-of-joseon/ — 원격 브라우저로 타이틀 화면 로드 확인(`sprint34d/live-01-title.png`), **HTTP 200 · `mainPack 'index.pck?v=1882496&h=15f1ab37'`**
- **main `eea602b`** (코드·테스트·문서 `34740bd` → 웹 빌드 `d5bb493` → 핀 `eea602b`) / **gh-pages `5165ce6`** (빌드 `030cb58` → 핀)
- **index.pck 1,882,496B `h=15f1ab37`** — 직전 1,876,976B(`c67ef709`) 대비 **+5,520B(+0.29%)**. Pages / raw@030cb58 / jsDelivr@030cb58 / fastly@030cb58 / raw·jsDelivr@5165ce6 모두 `15f1ab37` 일치
- `export_presets.cfg` exclude(`docs/*, assets/chars/*, data/chars_v2.json`) 그대로 — pck 검색: `chars_v2` 0 · `assets/chars/` 0 · `test_core_loop` 0 · `design-references`/`docs/`/`.webp` 각 1건은 `data/chars_sheet_v1.json`의 source 표기뿐. `scripts/main.gdc`에 신규 상수·메서드(`PRINCE_RIDER_BASE_OFFSET=28.0`, `get_dokkaebi_weapon_kind` 등) 포함 확인(`sprint34d/pck-probe.txt`)
- 배포 로그: `sprint34d/deploy.log`

## 8. 솔직한 한계
- 세자는 여전히 **선 자세 스프라이트 합성**(발밑을 안장에 올림). 전용 승마 포즈는 아님 — "안장 위에 서 있는" 인상은 남는다.
- 도깨비 몽둥이는 폴리곤 대신 사각형 2개(머리·손잡이) 조합, 쌍단도는 선 2줄 — 드로우 비용을 줄인 픽셀 실루엣이라 곡선·장식은 단순하다. swift의 붉은 두건 자락은 미복원(무기 아님).
- 성능 델타 +10~16%(헤드리스 드로우 기록 기준). 실제 GL 렌더/실기기 미검증(모바일은 1280×720 렌더를 640×360으로 축소 저장).
- `docs/design-references/*.webp`, 취소된 34B 잔여물(`assets/chars/`, `data/chars_v2.json`)은 untracked 유지, `export_presets.cfg` exclude 그대로.
