import Foundation

typealias JSON = [String: Any]

enum Parsing {
    static func date(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        return try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }

    static func plain(_ value: Any?) -> String {
        (value as? [JSON] ?? []).compactMap { $0["plain_text"] as? String }.joined()
    }

    static func database(_ value: JSON) -> Database? {
        guard let id = value["id"] as? String, let props = value["properties"] as? [String: JSON],
            value["in_trash"] as? Bool != true
        else { return nil }
        func properties(_ type: String) -> [(Property, JSON)] {
            props.compactMap { name, value in
                guard value["type"] as? String == type, let id = value["id"] as? String else { return nil }
                return (Property(id: id, name: name), value)
            }
            .sorted { $0.0.name.localizedStandardCompare($1.0.name) == .orderedAscending }
        }
        let statuses = properties("status").map { property, value in
            let groups = (value["status"] as? JSON)?["groups"] as? [JSON] ?? []
            // 그룹은 할 일 → 진행 중 → 완료 순서로 고정돼 있고, 이름은 언어에 따라 다를 수 있어 마지막 그룹을 쓴다.
            let finished = groups.first { $0["name"] as? String == "Complete" } ?? groups.last
            return Database.Status(property: property, finished: Set(finished?["option_ids"] as? [String] ?? []))
        }
        let name = plain(value["title"])
        return Database(
            id: id, name: name.isEmpty ? "이름 없는 DB" : name, url: (value["url"] as? String).flatMap(URL.init(string:)),
            people: properties("people").map(\.0), statuses: statuses, dates: properties("date").map(\.0))
    }

    static func ticket(_ page: JSON, in database: WatchedDatabase? = nil) -> Ticket? {
        guard let id = page["id"] as? String, let edited = date(page["last_edited_time"]),
            let created = date(page["created_time"])
        else { return nil }
        let props = Array((page["properties"] as? [String: JSON] ?? [:]).values)
        func property(_ id: String) -> JSON? { props.first { $0["id"] as? String == id } }

        let title = plain(props.first { $0["type"] as? String == "title" }?["title"])
        var key: String?
        if let unique = props.first(where: { $0["type"] as? String == "unique_id" })?["unique_id"] as? JSON,
            let number = unique["number"] as? Int
        {
            key = [unique["prefix"] as? String, String(number)].compactMap { $0 }.joined(separator: "-")
        }
        var status: Ticket.Status?
        if let wanted = database?.status, let value = property(wanted.id)?["status"] as? JSON,
            let id = value["id"] as? String, let name = value["name"] as? String
        {
            status = Ticket.Status(id: id, name: name)
        }
        var dates: [String: String] = [:]
        for wanted in database?.dates ?? [] {
            guard let value = property(wanted.id)?["date"] as? JSON, let start = value["start"] as? String else {
                continue
            }
            dates[wanted.id] = [start, value["end"] as? String].compactMap { $0 }.joined(separator: " ~ ")
        }
        return Ticket(
            id: id, databaseID: database?.id, key: key, title: title.isEmpty ? "제목 없음" : title,
            url: (page["url"] as? String).flatMap(URL.init(string:)), status: status,
            isFinished: status.map { database?.finished.contains($0.id) == true } ?? false, dates: dates,
            createdAt: created, creatorID: (page["created_by"] as? JSON)?["id"] as? String,
            editedAt: edited, editorID: (page["last_edited_by"] as? JSON)?["id"] as? String)
    }

    static func comment(_ value: JSON) -> Comment? {
        guard let id = value["id"] as? String, let created = date(value["created_time"]) else { return nil }
        let rich = value["rich_text"] as? [JSON] ?? []
        let mentions = rich.compactMap { (($0["mention"] as? JSON)?["user"] as? JSON)?["id"] as? String }
        return Comment(
            id: id, authorID: (value["created_by"] as? JSON)?["id"] as? String,
            text: plain(rich), mentions: Set(mentions), createdAt: created)
    }
}

/// Notion 링크에서 페이지 ID를 꺼낸다. 피크 보기 링크(`?p=`)는 그 안의 페이지를 가리킨다.
public func notionPageID(from text: String) -> String? {
    guard let parts = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
        let host = parts.host,
        ["notion.so", "notion.com", "notion.site"].contains(where: { host == $0 || host.hasSuffix("." + $0) })
    else { return nil }
    let peek = parts.queryItems?.first { $0.name == "p" }?.value
    let source = (peek ?? parts.path.split(separator: "/").last.map(String.init) ?? "").replacing("-", with: "")
    let id = source.suffix(32).lowercased()
    return id.count == 32 && id.allSatisfy(\.isHexDigit) ? id : nil
}
