# Notion Inbox

Notion에서 나에게 지정된 티켓의 변경과 댓글을 Mac 알림으로 보내고 상단바에 모아 보여 주는 앱이다. Notion 앱이나 브라우저가 꺼져 있어도 동작한다.

- **Mac 알림**: 새로 지정됨, 상태 변경, 일정 변경, 댓글, 나를 멘션한 댓글. 종류별로 끌 수 있다.
- **상단바 목록**: 안 읽은 알림과 전체 알림. 누르면 Notion 페이지가 열린다.
- **DB 등록**: 확인할 DB와 속성을 설정에서 고른다. 속성 이름이 달라도 된다.

## 하지 못하는 것

**Notion 수신함을 그대로 보여 주는 앱이 아니다.** Notion 공식 API에는 수신함이 없어서, 등록한 DB와 페이지를 주기적으로 조회해 바뀐 것을 찾는다.

- 등록하지 않은 페이지의 멘션·댓글, 초대, 리마인더는 알 수 없다.
- 읽음 상태는 Notion과 연동되지 않는다.
- 해결된 댓글과 본문 일부에 단 댓글은 빠질 수 있다.
- 티켓은 1분, 댓글은 5분마다 확인한다. 댓글은 완료되지 않은 내 티켓 중 최근에 수정된 100개와 직접 추가한 페이지에서만 확인한다.

## 설치

macOS 14 이상과 Xcode(Swift 6)가 필요하다.

1. [Notion 연결](https://www.notion.so/profile/integrations)을 만든다. 콘텐츠 읽기, 댓글 읽기, 사용자 정보 읽기 권한이 필요하다. 쓰기 권한은 필요 없다.
2. 확인할 DB의 `⋯ → 연결`에서 만든 연결을 추가한다.
3. 터미널에서 토큰을 Keychain에 저장한다. 실행하면 토큰을 물어본다.

   ```sh
   security add-generic-password -U -a "$USER" -s notion-api-token -w
   ```

4. 앱을 설치하고 실행한다.

   ```sh
   scripts/install.sh
   ```

5. 상단바 아이콘의 `⋯ → 설정`에서 본인과 확인할 DB를 고른다.

처음 등록하면 최근 14일 안에 만들어진 내 티켓을 목록에 채운다. 그중 2일 안의 것만 안 읽음으로 두고, Mac 알림은 그 뒤에 생긴 변경부터 보낸다.

DB에 없는 페이지의 댓글도 확인하려면 Notion 링크를 복사한 뒤 `⋯ → 복사한 Notion 링크의 댓글 확인`을 누른다.

## 저장하는 것

- 토큰: Keychain(`notion-api-token`)
- 받은 알림과 티켓 제목·상태: `~/Library/Application Support/NotionInbox/state.json`(본인만 읽기 가능)
- 설정: `UserDefaults`(`io.github.eoeo0326.NotionInbox`)

요청은 `api.notion.com`에만 보낸다.

## 개발

```sh
swift test          # 테스트
scripts/bundle.sh   # build/Notion Inbox.app
```
