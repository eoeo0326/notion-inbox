import Foundation
import NotionClient
import Observation
import ServiceManagement

/// 사용자가 정한 설정. 토큰은 여기 두지 않는다(`Token`).
@MainActor
@Observable
final class Settings {
    var userID: String? { didSet { defaults.set(userID, forKey: "userID") } }
    var databases: [WatchedDatabase] {
        didSet { defaults.set(try? JSONEncoder().encode(databases), forKey: "databases") }
    }
    /// Mac 알림을 끈 종류. 목록에는 계속 남는다.
    var muted: Set<Event.Kind> {
        didSet { defaults.set(muted.map(\.rawValue).sorted(), forKey: "mutedKinds") }
    }

    @ObservationIgnored private let defaults = UserDefaults.standard

    init() {
        userID = defaults.string(forKey: "userID")
        databases =
            defaults.data(forKey: "databases").flatMap { try? JSONDecoder().decode([WatchedDatabase].self, from: $0) }
            ?? []
        muted = Set((defaults.stringArray(forKey: "mutedKinds") ?? []).compactMap(Event.Kind.init))
    }
}

@MainActor
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }
    static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    static func set(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}
