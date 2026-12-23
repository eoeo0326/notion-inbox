# Notion Inbox

Notion 공식 API로 나에게 지정된 티켓의 변경과 댓글을 확인하는 macOS 상단바 앱(Swift 6, SwiftUI, 외부 의존성 없음).

## 계정
- 이 레포의 git과 `gh`는 반드시 `eoeo0326`(eoeo0326@gmail.com) 계정으로만 쓴다. `gh auth switch`로 활성 계정을 바꾸지 않는다.
- 커밋 전에 `git config user.email`이 `eoeo0326@gmail.com`인지 확인한다. 새로 clone했다면 로컬 설정부터 한다.
- zsh에서는 `~/.zshenv`의 `gh` 함수가 계정을 골라 준다. bash 스크립트처럼 이 함수가 없는 곳에서는 `GH_TOKEN="$(gh auth token --user eoeo0326)" gh …`로 실행한다.

## 규칙
- Notion에는 읽기 요청만 보낸다. 비공식 내부 API(`token_v2`, `/api/v3`)는 쓰지 않는다.
- 공개 레포다. 토큰, DB ID, 특정 회사의 DB 속성 이름을 코드·테스트·문서에 넣지 않는다.
- 토큰은 Keychain에서 읽어 메모리에만 둔다. 저장하거나 기록하지 않는다.

## 명령
- `swift test`: 테스트
- `scripts/bundle.sh`: `build/Notion Inbox.app` 만들기
- `scripts/install.sh`: `~/Applications`에 설치하고 실행
