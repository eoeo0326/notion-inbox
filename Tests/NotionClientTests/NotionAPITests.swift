import Foundation
import Testing

@testable import NotionClient

private func api(_ reply: @escaping @Sendable (URLRequest) -> (Int, String, [String: String])) -> NotionAPI {
    NotionAPI(token: "test") { request in
        let (status, body, headers) = reply(request)
        return (
            Data(body.utf8),
            HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!
        )
    }
}

@Suite struct NotionAPITests {
    @Test func readsDatabaseAndTicketByPropertyID() async throws {
        let search = """
            {"next_cursor":null,"results":[{"id":"db","title":[{"plain_text":"Tasks"}],"url":"https://www.notion.so/db","properties":{
              "Owner":{"id":"o%3A","type":"people"},
              "Status":{"id":"s","type":"status","status":{"groups":[
                {"name":"To-do","option_ids":["1"]},{"name":"In progress","option_ids":["2"]},{"name":"Complete","option_ids":["3","4"]}]}},
              "Due":{"id":"d","type":"date"},"Name":{"id":"title","type":"title"}}}]}
            """
        // 등록한 뒤 Notion에서 Status를 "진행"으로, Due를 "마감"으로 바꾼 상황.
        let query = """
            {"next_cursor":null,"results":[{"id":"p1","url":"https://www.notion.so/p1",
             "created_time":"2026-12-22T01:02:00.000Z","last_edited_time":"2026-12-23T01:02:00.000Z",
             "created_by":{"id":"u0"},"last_edited_by":{"id":"u1"},"properties":{
              "Name":{"id":"title","type":"title","title":[{"plain_text":"예시 "},{"plain_text":"티켓"}]},
              "ID":{"id":"i","type":"unique_id","unique_id":{"prefix":"T","number":12}},
              "진행":{"id":"s","type":"status","status":{"id":"4","name":"Canceled"}},
              "마감":{"id":"d","type":"date","date":{"start":"2026-12-24","end":"2026-12-26"}}}}]}
            """
        let api = api { request in
            guard request.url!.path().hasSuffix("/query") else { return (200, search, [:]) }
            let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
            return body.contains("o%3A") && body.contains("on_or_after") ? (200, query, [:]) : (400, "{}", [:])
        }
        let database = try #require(try await api.databases().first)
        #expect(database.name == "Tasks")
        #expect(database.statuses.first?.finished == ["3", "4"])
        let watched = WatchedDatabase(
            database, people: database.people, status: database.statuses.first, dates: database.dates)
        let ticket = try #require(try await api.tickets(in: watched, assignee: "me", since: .now).first)
        #expect(ticket.key == "T-12")
        #expect(ticket.title == "예시 티켓")
        #expect(ticket.status?.name == "Canceled")
        #expect(ticket.isFinished)
        #expect(ticket.dates == ["d": "2026-12-24 ~ 2026-12-26"])
    }

    @Test func followsCommentPages() async throws {
        let comments = try await api { request in
            let second = request.url!.query()!.contains("start_cursor=next")
            let item = """
                {"id":"\(second ? "b" : "a")","created_time":"2026-12-23T01:02:00.000Z","created_by":{"id":"u1"},
                 "rich_text":[{"type":"mention","plain_text":"@나","mention":{"type":"user","user":{"id":"me"}}},
                              {"type":"text","plain_text":" 확인"}]}
                """
            return (200, "{\"results\":[\(item)],\"next_cursor\":\(second ? "null" : "\"next\"")}", [:])
        }.comments(pageID: "p1")
        #expect(comments.map(\.id) == ["a", "b"])
        #expect(comments[0].mentions == ["me"])
        #expect(comments[0].text == "@나 확인")
    }

    @Test func mapsErrors() async {
        await #expect(throws: NotionError.rateLimited(retryAfter: 90)) {
            try await api { _ in (429, "{}", ["Retry-After": "90"]) }.people()
        }
        await #expect(throws: NotionError.unauthorized) { try await api { _ in (401, "{}", [:]) }.people() }
        await #expect(throws: NotionError.forbidden) { try await api { _ in (403, "{}", [:]) }.people() }
        await #expect(throws: NotionError.notShared) { try await api { _ in (404, "{}", [:]) }.page("x") }
    }

    @Test func readsPageLinks() {
        let id = "0123456789abcdef0123456789abcdef"
        #expect(notionPageID(from: "https://www.notion.so/team/Title-\(id)?v=1") == id)
        #expect(notionPageID(from: "https://app.notion.com/p/\(id)") == id)
        #expect(notionPageID(from: "https://www.notion.so/team/ffffffffffffffffffffffffffffffff?p=\(id)&pm=s") == id)
        #expect(notionPageID(from: "https://example.com/\(id)") == nil)
        #expect(notionPageID(from: "https://www.notion.so/team") == nil)
    }
}
