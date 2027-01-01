# Sprint 35B — 월드맵 제목 중복 제거 + 하단 승선 명단 줄바꿈/잘림 수정

Sprint 35 검수(뮤즈8188 `seq 229`)에서 나온 수정 요청 2건만 반영한 소수정 패치.

## 1. 월드맵 제목 중복 제거
- 원인: 패널 상단 중앙 헤더 라벨(`wm_title`, 26px)과 `WorldMapCanvas._draw()` 좌상단 `draw_string(..., "조선 팔도 뱃길 — 섬 월드맵", 20px)`가 같은 문구를 두 번 그렸다.
- 수정:
  - `WorldMapCanvas._draw()`에서 캔버스 좌상단 중복 제목 `draw_string` 제거 → 제목은 패널 상단 중앙 헤더 한 곳만 남김.
  - 제목이 있던 자리(캔버스 로컬 y 32)로 캠페인 로드맵 문구(`roadmap_text`)를 올려 빈 공간 없이 정렬(우측 `섬을 눌러 출항 · M 닫기` 안내와 같은 기준선). 최장 상태(전 노드 `[완료]`) 실측 759px(14px)로 우측 안내 시작 x=828px과 겹침 0.
  - 월드맵 UI 생성부를 `_setup_world_map_ui()`로 분리하고 헤더 라벨을 `world_map_title_label` 멤버로 노출(검증용, 생성 내용은 기존과 동일).

## 2. 하단 승선 명단 줄바꿈/잘림 수정
- 원인: 우하단 `boarding_label`(폭 560px, 15px, `AUTOWRAP_WORD_SMART`)에 2번째 줄 문구 폭이 562px로 2px 초과 → 한글 음절 경계에서 `…승선 제` / `외)` 로 단어 중간 줄바꿈.
- 수정:
  - `get_boarding_summary_text()`를 의미 경계 3줄로 고정:
    1. `승선 명단 — 목수 B/C · 활잡이 B/C · 무관 B/C분대`
    2. `{은둔자 장수 …} · {삽살개 …}`
    3. `농민 N명은 섬에 남아 농사 유지 (방랑자·백성 승선 제외)`
  - 각 줄 실측 폭(15px): 319px · 195px(동행 시 195px) · 354px(농민 두 자리 363px) — 모두 라벨 폭 560px 안에 여유 189px 이상. 괄호 문구 `(방랑자·백성 승선 제외)`가 줄 안에 통째로 유지된다.
  - 줄당 높이 16px × 3줄 = 48px ≤ 라벨 높이 66px, 요약 라벨(좌측)과 3줄 높이도 나란히 맞는다. 자동 줄바꿈은 추가로 발생하지 않는다(Label 실제 `get_line_count()` 3 · 표시 줄 3).
  - 문구 자체(수치·표기)는 바뀌지 않았다.

## 3. 검증
- **누적 회귀 1252/1252 PASS** — 기존 1250개 단언 수정 없이 통과 + 신규 S35B 2개. 로그: `sprint35b/tests-pass.txt`
  - S35B-1: 월드맵 열림 상태에서 오버레이 라벨 중 제목 문구 라벨 1개(중앙 정렬 26px 헤더) · `main.gd` 내 제목 리터럴 1회 · `WorldMapCanvas` 클래스 구역 내 중복 0회 · 캔버스 표시·로드맵 유지
  - S35B-2: 승선 명단 3줄 고정 · 최대 줄폭 354px ≤ 라벨 560px · 괄호 문구 줄내 유지 · 실제 Label 자동 줄바꿈 후 3줄(표시 3줄, 줄높이 16 × 3 ≤ 66) · 우측 잘림/단어 중간 끊김 0
- **스크린샷** `/workspace/kingdom-of-joseon-screenshots/sprint35b/` (로컬 Godot 4.8 GL 렌더 · Xvfb + llvmpipe · 1280×720):
  - `s35b-worldmap-info.png` — 제목 1회 · 승선 명단 3줄(은둔자·삽살개 없음)
  - `s35b-worldmap-info-companions.png` — 은둔자·삽살개 동행 상태에서도 3줄 유지
  - `tests-pass.txt` · `capture35b.{gd,log}` · `run_capture.sh` · `measure_font{,2}.gd`

## 4. 솔직한 한계
- 승선 명단은 폭 자동 줄바꿈에 맡기지 않고 `get_boarding_summary_text()`에서 3줄을 명시적으로 고정했다. 동반자 라벨(`balance.json`의 `companions.hermit/sapsal`)을 아주 길게 바꾸면 2번째 줄이 560px를 넘어 자동 줄바꿈될 수 있다(현재 문구 기준 여유 365px).
- 좌측 요약 라벨(`world_map_summary_label`)의 줄바꿈은 이번 범위 밖으로 그대로 두었다(기존 3줄, 공백 경계에서만 줄바꿈).
- 실기기 터치·모바일 성능·오디오는 이번에도 미검증(로컬 Godot GL 렌더 기준). 조건부 히든 이벤트·한강 뱃길 미니 스테이지·성능 변경은 범위 밖으로 손대지 않았다.

## 5. 배포 / 해시 (2027-01-02)
- 라이브: https://minkh-pixel.github.io/kingdom-of-joseon/ — HTTP 200 · `mainPack 'index.pck?v=1898928&h=ce54e003'` · 원격 브라우저 타이틀 로드 확인(`sprint35b/live-01-title.png`)
- **main**: 소스 `f03df52` → 웹 빌드 `c32cbdd` → 미러 핀 `f595902` (→ 본 문서 해시 기록 커밋)
- **gh-pages**: 빌드 `a9c2521` → 핀 `955f264`
- **index.pck 1,898,928B `h=ce54e003`** — 직전 1,897,728B(`15614aed`) 대비 **+1,200B(+0.06%)**. Pages / raw@a9c2521 / jsDelivr@a9c2521 / fastly@a9c2521 / raw@955f264 / jsDelivr@955f264 모두 `ce54e003` 일치(Pages는 7회차에 새 해시).
- `export_presets.cfg` exclude 그대로 — pck 검색: `chars_v2` 0 · `assets/chars/` 0 · `test_core_loop` 0 · `design-references`/`docs/`/`.webp` 각 1건은 기존 `data/chars_sheet_v1.json` source 표기뿐. 스크립트 로드 확인: `_setup_world_map_ui`·`get_boarding_summary_text` 존재, 소스 내 제목 리터럴 1회(`sprint35b/pck-probe.txt`).
- 배포 로그·검증 기록: `sprint35b/deploy.log`
