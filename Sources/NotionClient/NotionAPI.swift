import Foundation

/// Notion 공식 API. 읽기 요청만 보낸다.
public struct NotionAPI: Sendable {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    private let token: String
    private let transport: Transport

    public init(token: String, transport: Transport? = nil) {
        self.token = token
        if let transport {
            self.transport = transport
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 15
            let session = URLSession(configuration: config)
            self.transport = { try await session.data(for: $0) }
        }
    }

    public func people() async throws -> [Person] {
        try await pages { try await send("users", query: Self.cursor($0)) }.compactMap { user in
            guard let id = user["id"] as? String, let name = user["name"] as? String else { return nil }
            return Person(id: id, name: name, isBot: user["type"] as? String == "bot")
        }
    }

    /// 연결에 공유된 DB 전부. 응답에 속성까지 들어 있어 DB마다 따로 묻지 않는다.
    public func databases() async throws -> [Database] {
        try await pages(
            "search", body: ["filter": ["property": "object", "value": "data_source"]]
        ).compactMap(Parsing.database)
    }

    /// 나에게 지정된 티켓. `since`가 있으면 그 뒤에 수정된 것만 가져온다.
    public func tickets(in database: WatchedDatabase, assignee: String, since: Date?) async throws -> [Ticket] {
        var filter: JSON = [
            "or": database.people.map { ["property": $0.id, "people": ["contains": assignee]] as JSON }
        ]
        if let since {
            let edited: JSON = [
                "timestamp": "last_edited_time",
                "last_edited_time": ["on_or_after": since.formatted(.iso8601)],
            ]
            filter = ["and": [filter, edited]]
        }
        return try await pages("data_sources/\(database.id)/query", body: ["filter": filter])
            .compactMap { Parsing.ticket($0, in: database) }
    }

    public func page(_ id: String) async throws -> Ticket {
        guard let ticket = Parsing.ticket(try await send("pages/\(id)")) else { throw NotionError.unexpectedResponse }
        return ticket
    }

    public func comments(pageID: String) async throws -> [Comment] {
        try await pages {
            try await send("comments", query: Self.cursor($0) + [URLQueryItem(name: "block_id", value: pageID)])
        }.compactMap(Parsing.comment)
    }

    // MARK: 요청

    private func pages(_ path: String, body: JSON) async throws -> [JSON] {
        try await pages { cursor in
            var body = body
            body["page_size"] = 100
            if let cursor { body["start_cursor"] = cursor }
            return try await send(path, body: body)
        }
    }

    private static func cursor(_ value: String?) -> [URLQueryItem] {
        [URLQueryItem(name: "page_size", value: "100")]
            + (value.map { [URLQueryItem(name: "start_cursor", value: $0)] } ?? [])
    }

    private func pages(_ load: (String?) async throws -> JSON) async throws -> [JSON] {
        var all: [JSON] = []
        var cursor: String?
        repeat {
            let response = try await load(cursor)
            guard let results = response["results"] as? [JSON] else { throw NotionError.unexpectedResponse }
            all += results
            cursor = response["next_cursor"] as? String
        } while cursor != nil
        return all
    }

    private func send(_ path: String, query: [URLQueryItem] = [], body: JSON? = nil) async throws -> JSON {
        var url = URL(string: "https://api.notion.com/v1/\(path)")!
        if !query.isEmpty { url.append(queryItems: query) }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("2025-09-03", forHTTPHeaderField: "Notion-Version")
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await transport(request)
        guard let http = response as? HTTPURLResponse else { throw NotionError.unexpectedResponse }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? JSON
        switch http.statusCode {
        case 200:
            guard let json else { throw NotionError.unexpectedResponse }
            return json
        case 401: throw NotionError.unauthorized
        case 403: throw NotionError.forbidden
        case 404: throw NotionError.notShared
        case 429:
            let wait = http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init) ?? 60
            throw NotionError.rateLimited(retryAfter: wait)
        default: throw NotionError.http(http.statusCode, json?["message"] as? String ?? "")
        }
    }
}
