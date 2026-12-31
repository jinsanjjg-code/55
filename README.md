# rp

> **개발 기준 저장소: [jinsanjjg-code/55](https://github.com/jinsanjjg-code/55). 이 프로젝트의 모든 개발과 변경은 이 저장소에서만 수행한다.**

## [⬇ 최신 윈도우 빌드 받기](https://github.com/jinsanjjg-code/55/releases/latest) · [전체 릴리즈](https://github.com/jinsanjjg-code/55/releases)

Godot 4.4.1 로우폴리 오픈월드 RPG. 압축을 풀고 `rp.exe`를 실행한다 (DLL은 같은 폴더에 둔다).

## 조작

| 키 | 동작 |
|---|---|
| WASD / Shift / Space | 도보 이동 / 달리기 / 점프 |
| 마우스 드래그 / 휠 | 시점 / 확대 |
| I | 탈것 인벤토리 열기/닫기 |
| E | 근처 탈것 탑승·하차 / NPC 대화 |
| 헬리콥터: WASD / Space / Ctrl | 전후좌우 비행 / 상승 / 하강 |
| 오토바이·보트: W/S / A/D / Space | 가속·후진 / 조향 / 제동 |
| 1~7 | 날씨 |
| T / F | 지역 이동 / 동굴·던전 출입 |

## 탈것 및 월드 물리

- 인벤토리에 스팀펑크 헬리콥터, 스팀펑크 오토바이, 스팀펑크 보트가 기본 제공된다. 인벤토리에서 탈것을 선택하면 월드에 소환되어 바로 탑승한다.
- 탈것은 절차적으로 생성된 로우폴리 외형, 움직이는 로터·바퀴·패들휠·증기 배출, 탈것별 탑승자 포즈를 가진다.
- 세 탈것은 모두 Godot 3D 물리 월드에 등록된다. 지형 청크의 정적 충돌, 동적 물체와의 충돌, 중력, 날씨 바람을 공유한다.
- 보트와 물에 빠진 동적 물체에는 강·바다의 수면을 기준으로 부력과 유체 저항이 적용된다.
- 플레이어와 NPC는 경사·바닥 스냅·충돌을 사용하는 CharacterBody3D이며, 월드의 밀 수 있는 상자와 바위는 RigidBody3D로 작동한다.

## 문서
- [개발 저장소 및 작업 범위 규칙](DEVELOPMENT_RULES.md) — 모든 작업은 `jinsanjjg-code/55`에서만 수행
- [AI 작업 지침](AGENTS.md)
- [Claude 작업 지침 및 캐시 원칙](CLAUDE.md)
- [원본 저장소 정보](UPSTREAM.md) — 읽기 전용 참고 대상

효과음과 BGM은 [Nuked OPL3](https://github.com/nukeykt/Nuked-OPL3) (LGPL-2.1)를 사용한다.
