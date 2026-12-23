import Foundation

public struct Person: Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let isBot: Bool

    public init(id: String, name: String, isBot: Bool) {
        self.id = id
        self.name = name
        self.isBot = isBot
    }
}

public struct Property: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// 연결에 공유된 DB와 등록할 때 고를 수 있는 속성.
public struct Database: Equatable, Sendable, Identifiable {
    public struct Status: Equatable, Sendable, Identifiable {
        public let property: Property
        /// "완료" 그룹에 속한 옵션 ID.
        public let finished: Set<String>
        public var id: String { property.id }
    }

    public let id: String
    public let name: String
    public let url: URL?
    public let people: [Property]
    public let statuses: [Status]
    public let dates: [Property]
}

/// 사용자가 등록한 DB. Notion에서 이름을 바꿔도 동작하도록 속성은 ID로 찾는다.
public struct WatchedDatabase: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let people: [Property]
    public let status: Property?
    public let finished: Set<String>
    public let dates: [Property]

    public init(_ database: Database, people: [Property], status: Database.Status?, dates: [Property]) {
        id = database.id
        name = database.name
        self.people = people
        self.status = status?.property
        finished = status?.finished ?? []
        self.dates = dates
    }
}

public struct Ticket: Codable, Equatable, Sendable, Identifiable {
    public struct Status: Codable, Equatable, Sendable {
        public var id: String
        public var name: String
    }

    public var id: String
    /// 등록한 DB에서 찾은 티켓이면 그 DB. 링크로 직접 추가한 페이지는 nil.
    public var databaseID: String?
    public var key: String?
    public var title: String
    public var url: URL?
    public var status: Status?
    public var isFinished: Bool
    /// 날짜 속성 ID → "시작 ~ 끝"
    public var dates: [String: String]
    public var createdAt: Date
    public var creatorID: String?
    public var editedAt: Date
    public var editorID: String?
}

public struct Comment: Equatable, Sendable, Identifiable {
    public let id: String
    public let authorID: String?
    public let text: String
    public let mentions: Set<String>
    public let createdAt: Date
}

public struct Event: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable, CaseIterable { case assigned, status, schedule, mention, comment }

    public var id: String
    public var kind: Kind
    public var pageTitle: String
    public var actor: String?
    public var text: String
    public var date: Date
    public var url: URL?
    public var isRead: Bool
}

public enum NotionError: Error, Equatable, Sendable {
    case unauthorized
    /// 연결에 이 종류의 요청 권한(사용자 정보, 댓글 읽기 등)이 없다.
    case forbidden
    case notShared
    case rateLimited(retryAfter: TimeInterval)
    case http(Int, String)
    case unexpectedResponse
}
