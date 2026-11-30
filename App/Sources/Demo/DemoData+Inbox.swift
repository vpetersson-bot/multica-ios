#if DEBUG
    import Foundation

    /// The inbox for `-ui-demo`: active, snoozed and archived notifications
    /// with the issue fields the filters read. Snooze, unsnooze, archive and
    /// unarchive move rows between the lists for the rest of the launch.
    enum DemoInbox {
        static func response(method: String, path: String, body: Data?) -> String? {
            let parts = path.split(separator: "/").map(String.init)
            guard parts.count >= 2, parts[0] == "api", parts[1] == "inbox" else { return nil }
            return state.withLock { (rows: inout [Row]) -> String? in
                switch (method, parts.count > 2 ? parts[2] : nil, parts.count > 3 ? parts[3] : nil) {
                case ("GET", nil, _): return encode(rows.filter { !$0.archived && !$0.isSnoozed })
                case ("GET", "unread-summary", _):
                    let unread = Set(rows.filter { !$0.archived && !$0.isSnoozed && !$0.read }.map(\.issue)).count
                    return #"[{"workspace_id":"ws-1","count":\#(unread)}]"#
                case ("GET", "snoozed", _): return snoozed(rows)
                case ("GET", "archived", "page"):
                    return #"{"items":\#(encode(newestPerIssue(rows.filter(\.archived)))),"next_cursor":null,"has_more":false}"#
                case ("GET", "archived", "facets"): return facets(newestPerIssue(rows.filter(\.archived)))
                case ("POST", "mark-all-read", _), ("POST", "archive-all-read", _):
                    let archive = parts[2] == "archive-all-read"
                    for index in rows.indices where !rows[index].archived && !rows[index].isSnoozed {
                        if archive { rows[index].archived = rows[index].read } else { rows[index].read = true }
                    }
                    return #"{"count":1}"#
                case ("POST", let id?, let action?):
                    guard let row = rows.first(where: { $0.id == id }) else { return nil }
                    for index in rows.indices where rows[index].issue == row.issue {
                        switch action {
                        case "read": rows[index].read = true
                        case "archive": rows[index].archived = true
                        case "unarchive": rows[index].archived = false
                        case "snooze":
                            rows[index].snoozedUntil = until(body) ?? Date().addingTimeInterval(3600)
                            rows[index].snoozedAt = Date()
                        case "unsnooze":
                            rows[index].snoozedUntil = nil
                            rows[index].snoozedAt = nil
                        default: break
                        }
                    }
                    if action == "snooze" || action == "unsnooze" {
                        return #"{"issue_id":"\#(row.issue)","count":1}"#
                    }
                    return rows.first { $0.id == id }.map { encode($0) }
                default: return nil
                }
            }
        }

        struct Row {
            var id: String
            var issue: String
            var number: Int
            var title: String
            var type: String
            var actor: String
            var status: String
            var priority: String
            var assignee: String
            var labels: [String]
            var hoursAgo: Double
            var read = false
            var archived = false
            var snoozedUntil: Date?
            var snoozedAt: Date?

            var isSnoozed: Bool { snoozedUntil.map { $0 > Date() } ?? false }
            var createdAt: Date { Date().addingTimeInterval(-hoursAgo * 3600) }
        }

        private final class State: @unchecked Sendable {
            private let lock = NSLock()
            private var rows: [Row]

            init(_ rows: [Row]) { self.rows = rows }

            func withLock<T>(_ body: (inout [Row]) -> T) -> T {
                lock.lock()
                defer { lock.unlock() }
                return body(&rows)
            }
        }

        private static let state = State([
            Row(
                id: "n1", issue: "i2", number: 2, title: "Inbox swipe actions feel sluggish", type: "agent_completed", actor: "agent:ag1",
                status: "in_review", priority: "urgent", assignee: "agent:ag1", labels: ["l1", "l2"], hoursAgo: 0.1),
            Row(
                id: "n2", issue: "i3", number: 3, title: "Design the issue detail screen", type: "mentioned", actor: "member:u2",
                status: "in_review", priority: "medium", assignee: "member:u1", labels: ["l1"], hoursAgo: 0.5),
            Row(
                id: "n3", issue: "i7", number: 7, title: "Stripe webhook retries", type: "agent_blocked", actor: "agent:ag2",
                status: "blocked", priority: "high", assignee: "agent:ag2", labels: [], hoursAgo: 17, read: true),
            Row(
                id: "n4", issue: "i4", number: 4, title: "Realtime reconnect drops events", type: "new_comment", actor: "member:u2",
                status: "todo", priority: "high", assignee: "agent:ag1", labels: ["l2"], hoursAgo: 20,
                snoozedUntil: Date().addingTimeInterval(26 * 3600), snoozedAt: Date().addingTimeInterval(-3600)),
            Row(
                id: "n5", issue: "i1", number: 1, title: "Ship sign-in with one-time codes", type: "status_changed", actor: "member:u1",
                status: "done", priority: "high", assignee: "member:u1", labels: ["l1"], hoursAgo: 50, read: true, archived: true),
            Row(
                id: "n6", issue: "i6", number: 6, title: "Write onboarding copy", type: "issue_assigned", actor: "member:u2",
                status: "backlog", priority: "low", assignee: "member:u2", labels: [], hoursAgo: 80, read: true, archived: true),
        ])

        private static func until(_ body: Data?) -> Date? {
            guard let body, let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
                let string = json["until"] as? String
            else { return nil }
            return try? Date(string, strategy: .iso8601)
        }

        private static func newestPerIssue(_ rows: [Row]) -> [Row] {
            var seen: Set<String> = []
            return rows.sorted { $0.hoursAgo < $1.hoursAgo }.filter { seen.insert($0.issue).inserted }
        }

        private static func iso(_ date: Date) -> String { date.formatted(.iso8601) }

        private static func encode(_ row: Row) -> String {
            let actor = row.actor.split(separator: ":").map(String.init)
            let assignee = row.assignee.split(separator: ":").map(String.init)
            let labels = row.labels.map { #""\#($0)""# }.joined(separator: ",")
            var snooze = ""
            if let until = row.snoozedUntil, let at = row.snoozedAt {
                snooze = #","snoozed_until":"\#(iso(until))","snoozed_at":"\#(iso(at))""#
            }
            return #"""
                {"id":"\#(row.id)","workspace_id":"ws-1","actor_type":"\#(actor[0])","actor_id":"\#(actor[1])","type":"\#(row.type)","severity":"info","issue_id":"\#(row.issue)","issue_identifier":"ACME-\#(row.number)","title":"\#(row.title)","issue_status":"\#(row.status)","issue_priority":"\#(row.priority)","issue_project_id":"p1","issue_assignee_type":"\#(assignee[0])","issue_assignee_id":"\#(assignee[1])","issue_due_date":"2026-12-05","issue_label_ids":[\#(labels)],"read":\#(row.read),"archived":\#(row.archived),"created_at":"\#(iso(row.createdAt))"\#(snooze)}
                """#
        }

        private static func encode(_ rows: [Row]) -> String { "[" + rows.map { encode($0) }.joined(separator: ",") + "]" }

        private static func snoozed(_ rows: [Row]) -> String {
            let entries = newestPerIssue(rows.filter { !$0.archived && $0.isSnoozed })
                .sorted { ($0.snoozedUntil ?? .distantFuture) < ($1.snoozedUntil ?? .distantFuture) }
                .map { row in
                    let updates = rows.filter { $0.issue == row.issue }.count - 1
                    return #"""
                        {"issue_id":"\#(row.issue)","issue_identifier":"ACME-\#(row.number)","issue_title":"\#(row.title)","issue_status":"\#(row.status)","item_id":"\#(row.id)","snoozed_until":"\#(iso(row.snoozedUntil ?? Date()))","snoozed_at":"\#(iso(row.snoozedAt ?? Date()))","updates":\#(updates)}
                        """#
                }
            return "[" + entries.joined(separator: ",") + "]"
        }

        private static func facets(_ rows: [Row]) -> String {
            func counts(_ keys: [String]) -> String {
                let grouped = Dictionary(keys.map { ($0, 1) }, uniquingKeysWith: +)
                return "{" + grouped.map { #""\#($0.key)":\#($0.value)"# }.joined(separator: ",") + "}"
            }
            let types = rows.map { row -> String in
                switch row.type {
                case "mentioned": "mention"
                case "new_comment": "comment"
                case "issue_assigned": "assign"
                case "status_changed": "change"
                default: "run"
                }
            }
            return #"""
                {"statuses":\#(counts(rows.map(\.status))),"priorities":\#(counts(rows.map(\.priority))),"actors":\#(counts(rows.map(\.actor))),"types":\#(counts(types)),"projects":\#(counts(rows.map { _ in "p1" })),"assignees":\#(counts(rows.map(\.assignee))),"labels":\#(counts(rows.flatMap(\.labels))),"unread_count":\#(rows.filter { !$0.read }.count)}
                """#
        }
    }
#endif
