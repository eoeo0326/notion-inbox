import AppKit
import NotionClient
import UserNotifications

@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    var onOpen: ((String) -> Void)?
    private static let maxAtOnce = 5

    func start() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func isDenied() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    func post(_ events: [Event]) {
        if events.count > Self.maxAtOnce {
            return send(id: UUID().uuidString, title: "새 Notion 알림 \(events.count)건", body: "상단바에서 확인하세요.", url: nil)
        }
        for event in events {
            send(
                id: event.id, title: event.headline, body: [event.pageTitle, event.text].joined(separator: "\n"),
                url: event.url)
        }
    }

    func send(id: String, title: String, body: String, url: URL?) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        if let url { content.userInfo = ["url": url.absoluteString] }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, willPresent _: UNNotification) async
        -> UNNotificationPresentationOptions
    {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, didReceive response: UNNotificationResponse)
        async
    {
        let id = response.notification.request.identifier
        let url = (response.notification.request.content.userInfo["url"] as? String).flatMap(URL.init(string:))
        await MainActor.run {
            onOpen?(id)
            if let url { NSWorkspace.shared.open(url) }
        }
    }
}

extension Event {
    var headline: String {
        let who = actor.map { "\($0)님이 " } ?? ""
        return switch kind {
        case .assigned: "\(who)나를 지정했습니다"
        case .status: "\(who)상태를 바꿨습니다"
        case .schedule: "\(who)일정을 바꿨습니다"
        case .mention: "\(who)나를 멘션했습니다"
        case .comment: "\(who)댓글을 남겼습니다"
        }
    }
}
