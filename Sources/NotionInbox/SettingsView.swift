import NotionClient
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    let monitor: Monitor
    @Bindable var settings: Settings
    @State private var isAdding = false
    @State private var opensAtLogin = LoginItem.isOn
    @State private var loginMessage: String?

    var body: some View {
        Form {
            connection
            databases
            Section {
                ForEach(Event.Kind.allCases, id: \.self) { kind in
                    Toggle(kind.label, isOn: audible(kind))
                }
            } header: {
                Text("Mac 알림")
            } footer: {
                Text("꺼도 상단바 목록에는 남습니다.").foregroundStyle(.secondary)
            }
            Section("일반") {
                Toggle("로그인할 때 자동으로 실행", isOn: $opensAtLogin)
                    .onChange(of: opensAtLogin) { _, on in setLoginItem(on) }
                if let loginMessage { Text(loginMessage).font(.callout).foregroundStyle(.secondary) }
                if LoginItem.needsApproval {
                    Button("시스템 설정에서 허용하기") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 600)
        .task { await monitor.loadPeople() }
        .sheet(isPresented: $isAdding) { AddDatabaseView(monitor: monitor) }
    }

    @ViewBuilder private var connection: some View {
        Section("Notion 연결") {
            if monitor.people.isEmpty {
                Text(monitor.connectionProblem ?? "연결을 확인하는 중")
                if monitor.connectionProblem != nil {
                    Text("터미널에서 아래 명령을 실행하고, 물어보면 Notion 연결의 토큰을 붙여 넣으세요.")
                        .font(.callout).foregroundStyle(.secondary)
                    Text(Token.registerCommand).font(.callout.monospaced()).textSelection(.enabled)
                    Button("다시 확인") { Task { await monitor.loadPeople() } }
                }
            } else {
                Picker("본인", selection: person) {
                    Text("선택하세요").tag(String?.none)
                    ForEach(monitor.people) { Text($0.name).tag(String?.some($0.id)) }
                }
            }
        }
    }

    private var databases: some View {
        Section {
            ForEach(settings.databases) { database in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(database.name)
                        Text(database.summary).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("삭제", systemImage: "trash") { monitor.remove(database) }
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                }
            }
            Button("DB 추가") { isAdding = true }.disabled(monitor.people.isEmpty)
        } header: {
            Text("확인할 DB")
        } footer: {
            Text("이 DB에서 나에게 지정된 항목의 변경과 댓글을 확인합니다.").foregroundStyle(.secondary)
        }
    }

    private var person: Binding<String?> {
        Binding(get: { settings.userID }, set: { monitor.choose($0) })
    }

    private func audible(_ kind: Event.Kind) -> Binding<Bool> {
        Binding(
            get: { !settings.muted.contains(kind) },
            set: { on in if on { settings.muted.remove(kind) } else { settings.muted.insert(kind) } })
    }

    private func setLoginItem(_ on: Bool) {
        guard on != LoginItem.isOn else { return }
        do {
            try LoginItem.set(on)
            loginMessage = nil
        } catch {
            loginMessage = "바꾸지 못했습니다: \(error.localizedDescription)"
            opensAtLogin = LoginItem.isOn
        }
    }
}

/// DB를 고른 뒤 어떤 속성을 볼지 정한다.
struct AddDatabaseView: View {
    let monitor: Monitor
    @Environment(\.dismiss) private var dismiss
    @State private var all: [Database]?
    @State private var problem: String?
    @State private var search = ""
    @State private var selected: Database?
    @State private var people: Set<Property> = []
    @State private var statusID: String?
    @State private var dates: Set<Property> = []

    var body: some View {
        VStack(spacing: 0) {
            if let selected { options(selected) } else { list }
            Divider()
            HStack {
                if selected != nil { Button("뒤로") { selected = nil } }
                Spacer()
                Button("취소", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                if let selected {
                    Button("추가") { add(selected) }.keyboardShortcut(.defaultAction).disabled(people.isEmpty)
                }
            }
            .padding(12)
        }
        .frame(width: 440, height: 480)
        .task {
            do { all = try await monitor.availableDatabases() } catch { problem = Monitor.describe(error) }
        }
    }

    @ViewBuilder private var list: some View {
        if let all {
            let found = all.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
            TextField("DB 이름 검색", text: $search).textFieldStyle(.roundedBorder).padding(12)
            List(found) { database in
                HStack {
                    Button {
                        select(database)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(database.name)
                            Text(database.people.map(\.name).joined(separator: ", ")).font(.caption)
                                .foregroundStyle(.secondary).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    if let url = database.url { Link("Notion에서 보기", destination: url).font(.caption) }
                }
            }
            .overlay {
                if found.isEmpty {
                    ContentUnavailableView(
                        "DB가 없습니다", systemImage: "tray",
                        description: Text("Notion에서 DB의 연결 메뉴에 내 연결을 추가했는지, 사람 속성이 있는지 확인하세요."))
                }
            }
        } else if let problem {
            ContentUnavailableView("불러오지 못했습니다", systemImage: "exclamationmark.triangle", description: Text(problem))
        } else {
            ProgressView("DB를 불러오는 중").frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func options(_ database: Database) -> some View {
        Form {
            Section("\(database.name): 내가 지정됐는지 볼 속성") { toggles(database.people, $people) }
            if !database.statuses.isEmpty {
                Section("변경을 알릴 상태") {
                    Picker("상태 속성", selection: $statusID) {
                        Text("사용 안 함").tag(String?.none)
                        ForEach(database.statuses) { Text($0.property.name).tag(String?.some($0.id)) }
                    }
                }
            }
            if !database.dates.isEmpty { Section("변경을 알릴 일정") { toggles(database.dates, $dates) } }
        }
        .formStyle(.grouped)
    }

    private func toggles(_ properties: [Property], _ selection: Binding<Set<Property>>) -> some View {
        ForEach(properties) { property in
            Toggle(
                property.name,
                isOn: Binding(
                    get: { selection.wrappedValue.contains(property) },
                    set: { on in
                        if on {
                            selection.wrappedValue.insert(property)
                        } else {
                            selection.wrappedValue.remove(property)
                        }
                    }))
        }
    }

    private func select(_ database: Database) {
        people = Set(database.people)
        statusID = database.statuses.first?.id
        dates = []
        selected = database
    }

    private func add(_ database: Database) {
        monitor.add(
            WatchedDatabase(
                database, people: database.people.filter(people.contains),
                status: database.statuses.first { $0.id == statusID }, dates: database.dates.filter(dates.contains)))
        dismiss()
    }
}

extension WatchedDatabase {
    fileprivate var summary: String {
        (people + [status].compactMap { $0 } + dates).map(\.name).joined(separator: ", ")
    }
}

extension Event.Kind {
    fileprivate var label: String {
        switch self {
        case .assigned: "나에게 지정됨"
        case .status: "상태 변경"
        case .schedule: "일정 변경"
        case .mention: "나를 멘션한 댓글"
        case .comment: "그 밖의 댓글"
        }
    }
}
