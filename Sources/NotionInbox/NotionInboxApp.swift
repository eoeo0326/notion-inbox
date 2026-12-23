import NotionClient
import SwiftUI

@main
struct NotionInboxApp: App {
    @State private var monitor = Monitor()

    var body: some Scene {
        MenuBarExtra {
            InboxView(monitor: monitor)
        } label: {
            Image(systemName: monitor.tracker.unreadCount > 0 ? "tray.full.fill" : "tray")
            if monitor.tracker.unreadCount > 0 { Text("\(monitor.tracker.unreadCount)") }
        }
        .menuBarExtraStyle(.window)

        SwiftUI.Settings {
            SettingsView(monitor: monitor, settings: monitor.settings)
        }
    }
}

enum Tab: String, CaseIterable {
    case unread = "안 읽음"
    case all = "전체"
    case watched = "확인 중"
}

struct InboxView: View {
    let monitor: Monitor
    @State var tab = Tab.unread
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(spacing: 0) {
            header.padding(12)
            Divider()
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            footer.padding(.horizontal, 12).padding(.vertical, 8)
        }
        .frame(width: 400, height: 520)
    }

    private var header: some View {
        HStack {
            Picker("보기", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Button("새로고침", systemImage: "arrow.clockwise") { Task { await monitor.refresh() } }
                .labelStyle(.iconOnly)
                .disabled(monitor.isBusy)
        }
    }

    @ViewBuilder private var content: some View {
        switch monitor.phase {
        case .setupNeeded(let reason):
            ContentUnavailableView {
                Label("설정이 필요합니다", systemImage: "gearshape")
            } description: {
                Text(reason)
            } actions: {
                Button("설정 열기") { showSettings() }
            }
        case .starting where monitor.tracker == Tracker():
            ProgressView("티켓을 불러오는 중")
        default:
            if tab == .watched { watchedList } else { eventList }
        }
    }

    private var eventList: some View {
        let events = tab == .all ? monitor.tracker.events : monitor.tracker.events.filter { !$0.isRead }
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(events) { event in
                    EventRow(event: event) { monitor.open(event) }
                    Divider()
                }
                if events.isEmpty {
                    Text(tab == .all ? "아직 받은 알림이 없습니다." : "안 읽은 알림이 없습니다.")
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(40)
                }
            }
        }
    }

    private var watchedList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                section("내 티켓", monitor.tracker.activeTickets)
                section("직접 추가한 페이지", monitor.tracker.pinned, canRemove: true)
            }
        }
    }

    @ViewBuilder private func section(_ title: String, _ pages: [Ticket], canRemove: Bool = false) -> some View {
        Text("\(title) \(pages.count)").font(.caption).foregroundStyle(.secondary)
            .padding(.horizontal, 12).padding(.top, 14).padding(.bottom, 4)
        ForEach(pages) { page in
            HStack {
                Button {
                    if let url = page.url { NSWorkspace.shared.open(url) }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(page.title).lineLimit(1)
                        Text([page.key, page.status?.name].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                }
                .buttonStyle(.plain)
                if canRemove {
                    Button("그만 확인", systemImage: "xmark") { monitor.unpin(page) }
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
        }
    }

    private var footer: some View {
        HStack {
            Text(statusText).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            Spacer()
            Menu("더 보기", systemImage: "ellipsis.circle") {
                Button("모두 읽음으로 표시") { monitor.markRead() }.disabled(monitor.tracker.unreadCount == 0)
                Button("복사한 Notion 링크의 댓글 확인") { Task { await monitor.pinFromClipboard() } }
                Button("테스트 알림 보내기") { monitor.sendTestNotification() }
                Divider()
                Button("설정") { showSettings() }
                Button("종료") { NSApp.terminate(nil) }
            }
            .labelStyle(.iconOnly).menuStyle(.borderlessButton).fixedSize()
        }
    }

    private func showSettings() {
        // 상단바 앱은 활성 앱이 아니어서, 먼저 활성화하지 않으면 설정 창이 다른 창 뒤에 열린다.
        NSApp.activate()
        openSettings()
    }

    private var statusText: String {
        if case .failed(let reason) = monitor.phase { return reason }
        if let message = monitor.message { return message }
        if monitor.notificationsDenied { return "Mac 알림이 꺼져 있습니다. 시스템 설정 → 알림에서 켜세요." }
        if monitor.isBusy { return "확인하는 중" }
        return monitor.lastSuccess.map { "\($0.formatted(date: .omitted, time: .shortened))에 확인" } ?? ""
    }
}

struct EventRow: View {
    let event: Event
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(alignment: .top, spacing: 8) {
                Circle().fill(event.isRead ? .clear : .blue).frame(width: 7, height: 7).padding(.top, 5)
                    .accessibilityLabel(event.isRead ? "읽음" : "안 읽음")
                VStack(alignment: .leading, spacing: 3) {
                    Text(event.headline).fontWeight(event.isRead ? .regular : .semibold).lineLimit(1)
                    Text(event.pageTitle).font(.callout).lineLimit(1)
                    if !event.text.isEmpty { Text(event.text).font(.callout).foregroundStyle(.secondary).lineLimit(2) }
                    Text(event.date, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
            }
            .padding(12).contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
