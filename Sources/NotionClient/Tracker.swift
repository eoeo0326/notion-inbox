import Foundation

/// 지난 조회와 비교해 알림을 만든다. 첫 조회에서는 최근에 지정된 티켓과 댓글을 목록에만 채우고 알리지 않는다.
public struct Tracker: Codable, Equatable, Sendable {
    public private(set) var tickets: [String: Ticket] = [:]
    public private(set) var events: [Event] = []
    public var pinned: [Ticket] = []
    /// DB ID → 마지막으로 티켓을 조회한 시각. 없으면 아직 첫 조회 전이다.
    private var ticketChecks: [String: Date] = [:]
    private var watchedPages: Set<String> = []
    private var seenComments: Set<String> = []

    private static let maxEvents = 500
    /// 상태 속성이 없는 DB는 모든 티켓이 진행 중으로 보이므로, 댓글을 확인할 티켓 수를 제한한다.
    private static let maxActive = 100
    private static let day: TimeInterval = 24 * 3600
    private static let commentHistory = 30 * day
    private static let assignedHistory = 14 * day
    /// Notion의 읽음 상태는 알 수 없어, 첫 조회에서는 이 기간 안의 것만 안 읽음으로 둔다.
    private static let unreadHistory = 2 * day

    public init() {}

    public var activeTickets: [Ticket] {
        Array(tickets.values.filter { !$0.isFinished }.sorted { $0.editedAt > $1.editedAt }.prefix(Self.maxActive))
    }

    /// 댓글을 확인할 페이지.
    public var watched: [Ticket] {
        var ids = Set<String>()
        return (pinned + activeTickets).filter { ids.insert($0.id).inserted }
    }

    public var unreadCount: Int { events.count { !$0.isRead } }

    public func lastTicketCheck(in database: WatchedDatabase) -> Date? { ticketChecks[database.id] }

    /// 조회 시각만 다르면 같은 것으로 본다. 저장할 필요가 있는지 판단할 때 쓴다.
    public func hasSameContent(as other: Tracker) -> Bool {
        var other = other
        other.ticketChecks = ticketChecks
        return self == other
    }

    /// 새로 알릴 것을 돌려준다. 내가 직접 바꾼 것은 읽은 상태로 기록만 한다.
    public mutating func apply(
        tickets fetched: [Ticket], in database: WatchedDatabase, me: String, names: [String: String], at now: Date
    ) -> [Event] {
        let isBaseline = ticketChecks.updateValue(now, forKey: database.id) == nil
        var new: [Event] = []
        for ticket in fetched {
            let old = tickets.updateValue(ticket, forKey: ticket.id)
            func add(_ kind: Event.Kind, _ text: String) {
                new.append(
                    Event(
                        id: UUID().uuidString, kind: kind, pageTitle: ticket.title,
                        actor: ticket.editorID.flatMap { names[$0] }, text: text, date: ticket.editedAt,
                        url: ticket.url, isRead: ticket.editorID == me))
            }
            let statusName = database.status?.name ?? ""
            let statusText = ticket.status.map { "\(statusName): \($0.name)" } ?? ""
            if isBaseline {
                let age = now.timeIntervalSince(ticket.createdAt)
                guard age < Self.assignedHistory else { continue }
                new.append(
                    Event(
                        // 같은 DB를 지웠다가 다시 등록해도 겹치지 않게 ID를 고정한다.
                        id: "assigned-\(ticket.id)", kind: .assigned, pageTitle: ticket.title,
                        actor: ticket.creatorID.flatMap { names[$0] }, text: statusText, date: ticket.createdAt,
                        url: ticket.url, isRead: ticket.creatorID == me || age > Self.unreadHistory))
                continue
            }
            guard let old else {
                add(.assigned, statusText)
                continue
            }
            if old.status?.id != ticket.status?.id {
                add(.status, "\(statusName): \(old.status?.name ?? "없음") → \(ticket.status?.name ?? "없음")")
            }
            for date in database.dates where old.dates[date.id] != ticket.dates[date.id] {
                add(.schedule, "\(date.name): \(old.dates[date.id] ?? "없음") → \(ticket.dates[date.id] ?? "없음")")
            }
        }
        let unread = record(new)
        return isBaseline ? [] : unread
    }

    public mutating func apply(comments: [Comment], on page: Ticket, me: String, names: [String: String], at now: Date)
        -> [Event]
    {
        let isBaseline = watchedPages.insert(page.id).inserted
        var new: [Event] = []
        for comment in comments where seenComments.insert(comment.id).inserted {
            if isBaseline && now.timeIntervalSince(comment.createdAt) > Self.commentHistory { continue }
            new.append(
                Event(
                    id: comment.id, kind: comment.mentions.contains(me) ? .mention : .comment, pageTitle: page.title,
                    actor: comment.authorID.flatMap { names[$0] }, text: comment.text, date: comment.createdAt,
                    url: page.url, isRead: isBaseline || comment.authorID == me))
        }
        return record(new)
    }

    public mutating func markRead(_ id: String? = nil) {
        for index in events.indices where id == nil || events[index].id == id { events[index].isRead = true }
    }

    /// DB 등록을 해제한다. 이미 받은 알림은 목록에 남긴다.
    public mutating func forget(databaseID: String) {
        ticketChecks[databaseID] = nil
        tickets = tickets.filter { $0.value.databaseID != databaseID }
    }

    private mutating func record(_ new: [Event]) -> [Event] {
        let known = Set(events.map(\.id))
        let added = new.filter { !known.contains($0.id) }
        if !added.isEmpty {
            events = Array((events + added).sorted { $0.date > $1.date }.prefix(Self.maxEvents))
        }
        return added.filter { !$0.isRead }
    }
}

extension Sequence<Event> {
    /// 사용자가 끈 종류를 뺀, Mac 알림으로 보낼 것.
    public func audible(muted: Set<Event.Kind>) -> [Event] { filter { !muted.contains($0.kind) } }
}
