import AppKit
import NotionClient
import Observation

@MainActor
@Observable
final class Monitor {
    enum Phase: Equatable {
        case starting, ready
        case setupNeeded(String)
        case failed(String)
    }

    let settings = Settings()
    private(set) var phase: Phase = .starting
    private(set) var tracker = Tracker()
    private(set) var isBusy = false
    private(set) var lastSuccess: Date?
    private(set) var notificationsDenied = false
    /// 본인을 고를 때 보여 줄 사람. 비어 있으면 아직 Notion에 연결되지 않았다.
    private(set) var people: [Person] = []
    private(set) var connectionProblem: String?
    var message: String?

    private static let ticketInterval: TimeInterval = 60
    private static let commentInterval: TimeInterval = 300
    /// 바뀐 내용이 없어도 이 간격으로는 조회 시각을 저장한다.
    private static let idleSaveInterval: TimeInterval = 600
    /// 수정 시각은 분 단위로 잘리고 Mac 시계도 어긋날 수 있어 겹쳐서 조회한다.
    private static let overlap: TimeInterval = 300

    @ObservationIgnored private let notifier = Notifier()
    @ObservationIgnored private let file: URL
    @ObservationIgnored private var api: NotionAPI?
    @ObservationIgnored private var names: [String: String] = [:]
    @ObservationIgnored private var saved = Tracker()
    @ObservationIgnored private var lastSave = Date.distantPast
    @ObservationIgnored private var pending: [Event] = []
    @ObservationIgnored private var nextComments = Date.distantPast
    @ObservationIgnored private var blockedUntil = Date.distantPast
    @ObservationIgnored private var rateLimitedUntil = Date.distantPast
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var refreshRequested = false

    init() {
        let folder = URL.applicationSupportDirectory.appending(path: "NotionInbox")
        try? FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        file = folder.appending(path: "state.json")
        if let data = try? Data(contentsOf: file), let state = try? JSONDecoder().decode(Tracker.self, from: data) {
            tracker = state
            saved = state
        }
        notifier.onOpen = { [weak self] in self?.markRead($0) }
        Task {
            notifier.start()
            while !Task.isCancelled {
                await tick()
                try? await Task.sleep(for: .seconds(Self.ticketInterval))
            }
        }
    }

    /// 지금 바로 티켓과 댓글을 모두 확인한다. 조회 중이면 끝난 뒤 한 번 더 한다.
    func refresh() async {
        nextComments = .distantPast
        blockedUntil = .distantPast
        guard !isBusy else {
            refreshRequested = true
            return
        }
        await tick()
    }

    // MARK: 설정

    func loadPeople() async {
        do { _ = try await connect() } catch { connectionProblem = Self.describe(error) }
    }

    func choose(_ userID: String?) {
        guard userID != settings.userID else { return }
        settings.userID = userID
        // 다른 사람의 티켓과 알림이 섞이지 않게 처음부터 다시 시작한다.
        let pinned = tracker.pinned
        tracker = Tracker()
        tracker.pinned = pinned
        save()
        Task { await refresh() }
    }

    func availableDatabases() async throws -> [Database] {
        guard let api = try await connect() else { return [] }
        let registered = Set(settings.databases.map(\.id))
        return try await api.databases()
            .filter { !$0.people.isEmpty && !registered.contains($0.id) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func add(_ database: WatchedDatabase) {
        settings.databases.append(database)
        Task { await refresh() }
    }

    func remove(_ database: WatchedDatabase) {
        settings.databases.removeAll { $0.id == database.id }
        tracker.forget(databaseID: database.id)
        save()
    }

    // MARK: 목록

    func open(_ event: Event) {
        markRead(event.id)
        if let url = event.url { NSWorkspace.shared.open(url) }
    }

    func markRead(_ id: String? = nil) {
        tracker.markRead(id)
        save()
    }

    func pinFromClipboard() async {
        guard let text = NSPasteboard.general.string(forType: .string), let id = notionPageID(from: text) else {
            message = "클립보드에 Notion 페이지 링크가 없습니다."
            return
        }
        guard let api else {
            message = "Notion에 연결된 뒤 다시 시도하세요."
            return
        }
        do {
            let page = try await api.page(id)
            if !tracker.pinned.contains(where: { $0.id == page.id }) { tracker.pinned.append(page) }
            save()
            message = "‘\(page.title)’의 댓글을 확인합니다."
            await refresh()
        } catch {
            message = Self.describe(error)
        }
    }

    func unpin(_ page: Ticket) {
        tracker.pinned.removeAll { $0.id == page.id }
        save()
    }

    func sendTestNotification() {
        notifier.send(id: UUID().uuidString, title: "테스트 알림", body: "Notion Inbox 알림이 이렇게 표시됩니다.", url: nil)
    }

    // MARK: 조회

    private func tick() async {
        guard !isBusy, max(blockedUntil, rateLimitedUntil) < .now else { return }
        isBusy = true
        await check()
        isBusy = false
        if refreshRequested {
            refreshRequested = false
            await tick()
        }
    }

    private func check() async {
        notificationsDenied = await notifier.isDenied()
        do {
            guard let api = try await connect() else {
                phase = .setupNeeded(connectionProblem ?? "Notion에 연결하세요.")
                return
            }
            guard let me = settings.userID else {
                phase = .setupNeeded("본인을 선택하세요.")
                return
            }
            guard !settings.databases.isEmpty || !tracker.pinned.isEmpty else {
                phase = .setupNeeded("확인할 Notion DB를 추가하세요.")
                return
            }
            defer { flush() }
            try await checkTickets(api, me)
            flush()
            if nextComments <= .now {
                try await checkComments(api, me)
                nextComments = .now + Self.commentInterval
            }
            failures = 0
            lastSuccess = .now
            phase = .ready
        } catch {
            failures += 1
            // 연속 실패하면 2, 4, 8…분으로 늘려 최대 15분까지 쉰다. 첫 실패는 다음 차례에 바로 다시 시도한다.
            if failures > 1 { blockedUntil = .now + min(pow(2, Double(failures - 1)) * 60, 900) }
            if case NotionError.rateLimited(let retryAfter) = error { rateLimitedUntil = .now + retryAfter }
            phase = .failed(Self.describe(error))
        }
    }

    /// 토큰을 읽고 사람 목록을 받아 온다. 토큰이 없으면 nil.
    private func connect() async throws -> NotionAPI? {
        if let api { return api }
        guard let token = await Token.load() else {
            connectionProblem = "Keychain에 Notion 토큰이 없습니다."
            return nil
        }
        let candidate = NotionAPI(token: token)
        let users = try await candidate.people()
        names = Dictionary(users.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        people = users.filter { !$0.isBot }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        connectionProblem = nil
        api = candidate
        return candidate
    }

    private func checkTickets(_ api: NotionAPI, _ me: String) async throws {
        var failure: Error?
        for database in settings.databases {
            let start = Date.now
            let since = tracker.lastTicketCheck(in: database).map { $0 - Self.overlap }
            do {
                let found = try await api.tickets(in: database, assignee: me, since: since)
                // 기다리는 사이 사용자가 DB를 지우거나 본인을 바꿨으면 버린다.
                guard settings.userID == me, settings.databases.contains(database) else { continue }
                pending += tracker.apply(tickets: found, in: database, me: me, names: names, at: start)
            } catch NotionError.unauthorized {
                self.api = nil
                people = []
                throw NotionError.unauthorized
            } catch NotionError.http(let code, let text) {
                // 속성이 지워진 DB 하나 때문에 나머지를 멈추지 않는다.
                failure = NotionError.http(code, "\(database.name): \(text)")
            } catch NotionError.notShared {
                failure = NotionError.http(404, "\(database.name): 연결에 공유되지 않았거나 지워진 DB입니다.")
            }
        }
        if let failure { throw failure }
    }

    private func checkComments(_ api: NotionAPI, _ me: String) async throws {
        // 한 번에 3개씩 읽어 요청 제한에 걸리지 않게 한다.
        let pages = tracker.watched
        for start in stride(from: 0, to: pages.count, by: 3) {
            let results: [(Ticket, [Comment])]
            do {
                results = try await withThrowingTaskGroup(of: (Ticket, [Comment]).self) { group in
                    for page in pages[start..<min(start + 3, pages.count)] {
                        group.addTask {
                            do {
                                return (page, try await api.comments(pageID: page.id))
                            }// 지워졌거나 공유가 풀린 페이지 하나 때문에 나머지를 멈추지 않는다.
                            catch NotionError.notShared { return (page, []) }
                        }
                    }
                    var results: [(Ticket, [Comment])] = []
                    for try await result in group { results.append(result) }
                    return results
                }
            } catch NotionError.forbidden {
                // 댓글 권한이 없어도 티켓 변경은 계속 확인한다.
                message = "Notion 연결에 댓글 읽기 권한이 없어 댓글은 확인하지 않습니다."
                return
            }
            guard settings.userID == me else { return }
            for (page, comments) in results {
                pending += tracker.apply(comments: comments, on: page, me: me, names: names, at: .now)
            }
        }
    }

    /// 저장한 뒤 알린다. 순서가 반대면 그 사이 앱이 꺼졌을 때 같은 알림이 또 나간다.
    private func flush() {
        if !tracker.hasSameContent(as: saved) || lastSave < .now - Self.idleSaveInterval { save() }
        let events = pending.audible(muted: settings.muted)
        pending = []
        if !events.isEmpty { notifier.post(events) }
    }

    private func save() {
        do {
            lastSave = .now
            try JSONEncoder().encode(tracker).write(to: file, options: .atomic)
            saved = tracker
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        } catch {
            message = "상태를 저장하지 못했습니다."
        }
    }

    static func describe(_ error: Error) -> String {
        switch error {
        case NotionError.unauthorized: "Notion 토큰이 거부됐습니다."
        case NotionError.forbidden: "Notion 연결에 권한이 부족합니다. 사용자 정보와 콘텐츠 읽기 권한을 확인하세요."
        case NotionError.notShared: "Notion 연결에 공유되지 않은 페이지입니다."
        case NotionError.rateLimited: "요청이 많아 잠시 쉬고 있습니다. 자동으로 다시 시도합니다."
        case NotionError.http(let code, let text): "Notion 오류 \(code): \(text)"
        case is URLError: "Notion에 연결하지 못했습니다. 자동으로 다시 시도합니다."
        default: "Notion 응답을 읽지 못했습니다."
        }
    }
}
