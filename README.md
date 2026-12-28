# 킹덤오브조선 (Kingdom of Joseon) — 1단계 회색 박스 프로토타입

Godot 4.8 기반의 모바일 가로 화면(1280x720) 횡형 디펜스 전략 게임 프로토타입입니다.

## 현재 구현 범위 (v0)
- 왕 좌우 이동 (키보드 `A`/`D`, 방향키 / 모바일 터치 버튼)
- 동전 떨어뜨리기 (`Space`/`S`/`Down` / 중앙 하단 터치 버튼)
- 방랑자 모집 → 백성 → 도구 가판대(활/망치/낫) 전직 (활잡이/목수/농민)
- 고정 위치 벽(흙더미 → 목책 → 2단계 → 석성) 및 망루
- 낮/밤 사이클과 양쪽 귀문(포탈)에서 도깨비 웨이브 출현
- 왕 피격 시 동전 → 어보(옥새) 드랍 → 재피격 또는 어보 탈취 시 패배
- 수치 테이블 분리: `data/balance.json`

## 헤드리스 검증 실행
```bash
/workspace/tools/godot/godot4 --headless --path . --script res://scripts/tests/test_core_loop.gd
```

## 빌드 프리셋
- `Web`: 모바일 브라우저 터치 테스트용 (Godot 4.8 export templates 필요)
- `Android`: GitHub Actions 워크플로 초안(`.github/workflows/android-apk.yml`) 준비 완료 (저장소 연결 후 활성화)
