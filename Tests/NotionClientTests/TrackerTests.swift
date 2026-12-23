import Foundation
import Testing

@testable import NotionClient

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private let day: TimeInterval = 24 * 3600

private func database(_ id: String = "db") -> WatchedDatabase {
    let status = Database.Status(property: Property(id: "s", name: "Status"), finished: ["done"])
    let due = Property(id: "d", name: "Due")
    let owner = Property(id: "o", name: "Owner")
    return WatchedDatabase(
        Database(id: id, name: "Tasks", url: nil, people: [owner], statuses: [status], dates: [due]),
        people: [owner], status: status, dates: [due])
}

private func ticket(
    _ id: String = "t", in db: String = "db", status: String = "doing", dates: [String: String] = [:],
    by person: String = "other", age: TimeInterval = 90 * day
) -> Ticket {
    Ticket(
        id: id, databaseID: db, key: "T-1", title: "예시", url: nil, status: .init(id: status, name: status.capitalized),
        isFinished: status == "done", dates: dates, createdAt: now.addingTimeInterval(-age), creatorID: person,
        editedAt: now, editorID: person)
}

private func comment(_ id: String, by author: String = "other", mentions: Set<String> = [], ago: TimeInterval = 0)
    -> NotionClient.Comment
{
    NotionClient.Comment(
        id: id, authorID: author, text: "내용", mentions: mentions, createdAt: now.addingTimeInterval(-ago))
}

extension Tracker {
    fileprivate mutating func check(_ tickets: [Ticket], in db: WatchedDatabase = database()) -> [Event] {
        apply(tickets: tickets, in: db, me: "me", names: ["other": "동료"], at: now)
    }

    fileprivate mutating func check(_ comments: [NotionClient.Comment]) -> [Event] {
        apply(comments: comments, on: ticket(), me: "me", names: [:], at: now)
    }
}

@Suite struct TrackerTests {
    @Test func firstCheckFillsRecentAssignmentsSilently() {
        var tracker = Tracker()
        let new = tracker.check([
            ticket("new", age: 3600), ticket("mine", by: "me", age: 3600), ticket("week", age: 7 * day),
            ticket("old", age: 20 * day),
        ])
        #expect(new.isEmpty)
        #expect(Set(tracker.events.map(\.id)) == ["assigned-new", "assigned-mine", "assigned-week"])
        #expect(tracker.unreadCount == 1)
        #expect(tracker.activeTickets.count == 4)
    }

    @Test func reportsAssignmentStatusAndSchedule() {
        var tracker = Tracker()
        _ = tracker.check([ticket()])
        let new = tracker.check([ticket(status: "done", dates: ["d": "2026-12-24"]), ticket("u")])
        #expect(new.map(\.kind) == [.status, .schedule, .assigned])
        #expect(new.map(\.text) == ["Status: Doing → Done", "Due: 없음 → 2026-12-24", "Status: Doing"])
        #expect(new[0].actor == "동료")
        #expect(tracker.unreadCount == 3)
        // 완료된 티켓은 댓글을 더 확인하지 않는다.
        #expect(tracker.watched.map(\.id) == ["u"])
        // 같은 응답이 다시 와도 한 번만 알린다.
        #expect(tracker.check([ticket("u")]).isEmpty)
    }

    @Test func renamedStatusOptionIsNotAChange() {
        var tracker = Tracker()
        _ = tracker.check([ticket()])
        var renamed = ticket()
        renamed.status?.name = "In review"
        #expect(tracker.check([renamed]).isEmpty)
    }

    @Test func eachDatabaseHasItsOwnFirstCheck() {
        var tracker = Tracker()
        _ = tracker.check([ticket()])
        #expect(tracker.check([ticket("x", in: "db2", age: 3600)], in: database("db2")).isEmpty)
        #expect(tracker.check([ticket("y", in: "db2")], in: database("db2")).map(\.kind) == [.assigned])
    }

    @Test func registeringAgainDoesNotDuplicate() {
        var tracker = Tracker()
        _ = tracker.check([ticket(age: 3600)])
        tracker.markRead()
        tracker.forget(databaseID: "db")
        #expect(tracker.tickets.isEmpty)
        _ = tracker.check([ticket(age: 3600)])
        #expect(tracker.events.count == 1)
        #expect(tracker.unreadCount == 0)
    }

    @Test func myOwnChangesAreRecordedAsRead() {
        var tracker = Tracker()
        _ = tracker.check([ticket()])
        #expect(tracker.check([ticket(status: "review", by: "me")]).isEmpty)
        #expect(tracker.events.count == 1)
        #expect(tracker.unreadCount == 0)
    }

    @Test func commentsBaselineThenNotify() {
        var tracker = Tracker()
        let old = [comment("a", ago: 60), comment("ancient", ago: 90 * day)]
        #expect(tracker.check(old).isEmpty)
        #expect(tracker.events.map(\.id) == ["a"])
        let next = old + [comment("b", mentions: ["me"]), comment("c"), comment("d", by: "me")]
        let new = tracker.check(next)
        #expect(new.map(\.kind) == [.mention, .comment])
        #expect(new.audible(muted: [.comment]).map(\.id) == ["b"])
        tracker.markRead("b")
        #expect(tracker.unreadCount == 1)
        tracker.markRead()
        #expect(tracker.unreadCount == 0)
    }

    @Test func savesOnlyWhenContentChanges() throws {
        var tracker = Tracker()
        _ = tracker.check([ticket()])
        let saved = try JSONDecoder().decode(Tracker.self, from: JSONEncoder().encode(tracker))
        #expect(saved == tracker)
        _ = tracker.apply(tickets: [ticket()], in: database(), me: "me", names: [:], at: now + 60)
        #expect(tracker.hasSameContent(as: saved))
        _ = tracker.check([comment("a")])
        #expect(!tracker.hasSameContent(as: saved))
    }
}
