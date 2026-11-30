import Foundation

/// Notification kinds grouped the way a reader thinks about them. Mirrors the
/// web's `INBOX_TYPE_GROUPS` and the CASE in the server's archive query; any
/// kind not listed is `system`.
public enum InboxTypeGroup: String, CaseIterable, Codable, Sendable, Hashable {
    case mention, comment, assign, review, change, run, system

    public init(_ type: InboxItemType) {
        switch type.rawValue {
        case "mentioned", "doc_mentioned": self = .mention
        case "new_comment", "doc_comment", "reaction_added": self = .comment
        case "issue_assigned", "unassigned", "assignee_changed", "issue_subscribed": self = .assign
        case "review_requested": self = .review
        case "issue_created", "status_changed", "priority_changed", "start_date_changed", "due_date_changed",
            "children_done", "blockers_done":
            self = .change
        case "task_completed", "task_failed", "agent_blocked", "agent_completed": self = .run
        default: self = .system
        }
    }
}

/// When the notification arrived, in whole local calendar days.
public enum InboxReceivedFilter: String, CaseIterable, Codable, Sendable, Hashable {
    case today
    case last7Days = "last_7_days"
    case last30Days = "last_30_days"

    var days: Int {
        switch self {
        case .today: 1
        case .last7Days: 7
        case .last30Days: 30
        }
    }

    /// Start of the window: a local midnight, so it holds all day.
    public func start(now: Date, calendar: Calendar = .current) -> Date {
        let midnight = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -(days - 1), to: midnight) ?? midnight
    }
}

/// Whether an agent is working on the issue. Active inbox only.
public enum InboxAgentFilter: String, CaseIterable, Codable, Sendable, Hashable {
    case running, idle
}

/// A multi-value dimension; each can be flipped to "is not".
public enum InboxFilterDimension: String, CaseIterable, Codable, Sendable, Hashable {
    case type, actor, status, priority, project, assignee, label, dueDate

    static let notification: [InboxFilterDimension] = [.type, .actor]
    static let issue: [InboxFilterDimension] = [.status, .priority, .project, .assignee, .label, .dueDate]
}

/// The inbox filter, as on the web: OR within a dimension, AND between them,
/// "is not" per dimension. Values use the server's keys: actors and assignees
/// as `type:id` (`system` for the system), project and label ids, and
/// `InboxFilters.noneValue` for an unset project or assignee.
public struct InboxFilters: Codable, Hashable, Sendable {
    public static let noneValue = "none"

    // About the notification.
    public var types: [InboxTypeGroup] = []
    public var actors: [String] = []
    public var received: InboxReceivedFilter?
    public var unreadOnly = false
    // About its issue.
    public var statuses: [IssueStatus] = []
    public var priorities: [IssuePriority] = []
    public var projects: [String] = []
    public var assignees: [String] = []
    public var labels: [String] = []
    public var dueDates: [DueDateBucket] = []
    /// Active inbox only; the archive has no agent dimension.
    public var agent: InboxAgentFilter?
    public var negated: Set<InboxFilterDimension> = []

    public init() {}

    public func values(for dimension: InboxFilterDimension) -> [String] {
        switch dimension {
        case .type: types.map(\.rawValue)
        case .actor: actors
        case .status: statuses.map(\.rawValue)
        case .priority: priorities.map(\.rawValue)
        case .project: projects
        case .assignee: assignees
        case .label: labels
        case .dueDate: dueDates.map(\.rawValue)
        }
    }

    /// Dimensions narrowing the list, one per chip on the web.
    public var activeCount: Int {
        InboxFilterDimension.allCases.filter { !values(for: $0).isEmpty }.count
            + (unreadOnly ? 1 : 0) + (received == nil ? 0 : 1) + (agent == nil ? 0 : 1)
    }

    public var isEmpty: Bool { activeCount == 0 }

    /// What the archive can honour: no agent dimension.
    public var forArchive: InboxFilters {
        var copy = self
        copy.agent = nil
        return copy
    }

    public func isNegated(_ dimension: InboxFilterDimension) -> Bool {
        negated.contains(dimension) && !values(for: dimension).isEmpty
    }

    /// The archive endpoints' query, values sorted so it is stable.
    public func archivedQuery(now: Date = Date(), calendar: Calendar = .current) -> [URLQueryItem] {
        var items: [URLQueryItem] = []
        func list(_ name: String, _ values: [String]) {
            if !values.isEmpty { items.append(URLQueryItem(name: name, value: Set(values).sorted().joined(separator: ","))) }
        }
        list("types", types.map(\.rawValue))
        list("actors", actors)
        list("statuses", statuses.map(\.rawValue))
        list("priorities", priorities.map(\.rawValue))
        list("projects", projects)
        list("assignees", assignees)
        list("labels", labels)
        list("due_dates", dueDates.map(\.rawValue))
        list("negated", InboxFilterDimension.allCases.filter(isNegated).map(\.rawValue))
        if !dueDates.isEmpty { items.append(URLQueryItem(name: "today", value: InboxDay.string(for: now, calendar: calendar))) }
        if let received {
            // UTC with a `Z`: a `+` offset would arrive as a space.
            items.append(URLQueryItem(name: "received_after", value: received.start(now: now, calendar: calendar).formatted(.iso8601)))
        }
        if unreadOnly { items.append(URLQueryItem(name: "unread_only", value: "true")) }
        return items
    }
}

/// Faceted counts: how many rows selecting each value alone would show, every
/// other dimension applied. Keys are the filter values. Decodes the archive's
/// `GET /api/inbox/archived/facets` as well.
public struct InboxFacetCounts: Codable, Hashable, Sendable {
    public var types: [String: Int] = [:]
    public var actors: [String: Int] = [:]
    public var statuses: [String: Int] = [:]
    public var priorities: [String: Int] = [:]
    public var projects: [String: Int] = [:]
    public var assignees: [String: Int] = [:]
    public var labels: [String: Int] = [:]
    /// Rows "only unread" would leave.
    public var unread = 0

    public init() {}

    public func counts(for dimension: InboxFilterDimension) -> [String: Int] {
        switch dimension {
        case .type: types
        case .actor: actors
        case .status: statuses
        case .priority: priorities
        case .project: projects
        case .assignee: assignees
        case .label: labels
        case .dueDate: [:]
        }
    }

    enum CodingKeys: String, CodingKey {
        case types, actors, statuses, priorities, projects, assignees, labels
        case unread = "unread_count"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        types = try c.decodeIfPresent([String: Int].self, forKey: .types) ?? [:]
        actors = try c.decodeIfPresent([String: Int].self, forKey: .actors) ?? [:]
        statuses = try c.decodeIfPresent([String: Int].self, forKey: .statuses) ?? [:]
        priorities = try c.decodeIfPresent([String: Int].self, forKey: .priorities) ?? [:]
        projects = try c.decodeIfPresent([String: Int].self, forKey: .projects) ?? [:]
        assignees = try c.decodeIfPresent([String: Int].self, forKey: .assignees) ?? [:]
        labels = try c.decodeIfPresent([String: Int].self, forKey: .labels) ?? [:]
        unread = try c.decodeIfPresent(Int.self, forKey: .unread) ?? 0
    }
}

extension InboxItem {
    /// The `actors` filter value: `type:id`, or `system` for every system notification.
    public var actorKey: String? {
        guard let actorType else { return nil }
        if actorType == .system { return "system" }
        return actorID.map { "\(actorType.rawValue):\($0)" }
    }

    /// Out of the inbox at `now`: snoozed until later.
    public func isSnoozed(at now: Date) -> Bool {
        snoozedUntil.map { $0 > now } ?? false
    }

    /// When the row came back from a snooze on its own, or nil. A row written
    /// after the snooze ran out is newer than that and reads as itself.
    public func snoozeReturnedAt(now: Date) -> Date? {
        guard let until = snoozedUntil, until <= now, until > createdAt else { return nil }
        return until
    }

    /// Where the row sorts: when it arrived, or when it came back from a snooze.
    public func rowTime(now: Date) -> Date { snoozeReturnedAt(now: now) ?? createdAt }

    fileprivate func values(for dimension: InboxFilterDimension, today: Int?) -> [String]? {
        switch dimension {
        case .type: return [InboxTypeGroup(type).rawValue]
        case .actor: return actorKey.map { [$0] } ?? []
        default: break
        }
        // A notification without an issue answers no issue question.
        guard issueID != nil else { return nil }
        switch dimension {
        case .status: return issueStatus.map { [$0.rawValue] }
        case .priority: return issuePriority.map { [$0.rawValue] }
        case .project: return [issueProjectID ?? InboxFilters.noneValue]
        case .assignee:
            if let type = issueAssigneeType, let id = issueAssigneeID { return ["\(type.rawValue):\(id)"] }
            return [InboxFilters.noneValue]
        case .label: return issueLabelIDs ?? []
        case .dueDate:
            return DueDateBucket.allCases.filter { $0.matches(dueDate: issueDueDate, today: today) }.map(\.rawValue)
        case .type, .actor: return nil
        }
    }
}

/// Calendar days as plain day numbers, so date-only strings compare without time zones.
enum InboxDay {
    /// Days since 1970-01-01 for `YYYY-MM-DD` (a longer timestamp uses its date part).
    static func number(_ string: String?) -> Int? {
        guard let string, string.count >= 10 else { return nil }
        let parts = string.prefix(10).split(separator: "-")
        guard parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        return days(year: y, month: m, day: d)
    }

    static func number(for date: Date, calendar: Calendar) -> Int? {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        guard let y = c.year, let m = c.month, let d = c.day else { return nil }
        return days(year: y, month: m, day: d)
    }

    static func string(for date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    // Howard Hinnant's days_from_civil.
    private static func days(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }
}

extension DueDateBucket {
    /// Whether a `YYYY-MM-DD` due date falls in this bucket on day `today`.
    func matches(dueDate: String?, today: Int?) -> Bool {
        let due = InboxDay.number(dueDate)
        if self == .none { return due == nil }
        guard let due, let today else { return false }
        switch self {
        case .overdue: return due < today
        case .today: return due == today
        case .thisWeek:
            // 1970-01-01 was a Thursday; weeks start on Monday, as on the web.
            let weekday = ((today % 7) + 7 + 4) % 7
            let monday = today - (weekday + 6) % 7
            return due >= monday && due < monday + 7
        case .next7Days: return due >= today && due < today + 7
        default: return false
        }
    }
}

/// The web inbox's list logic (`packages/core/inbox/filters.ts`): one row per
/// issue, snoozed issues left out, the filters applied, newest first.
public enum InboxFiltering {
    /// Notifications grouped by issue, each group newest first.
    public static func groups(_ items: [InboxItem]) -> [[InboxItem]] {
        var order: [String] = []
        var groups: [String: [InboxItem]] = [:]
        for item in items {
            if groups[item.groupKey] == nil { order.append(item.groupKey) }
            groups[item.groupKey, default: []].append(item)
        }
        return order.map { groups[$0, default: []].sorted { $0.createdAt > $1.createdAt } }
    }

    private typealias Test = (InboxItem) -> Bool

    private struct Compiled {
        var notification: [(key: String, test: Test)] = []
        var issue: [(key: String, test: Test)] = []
    }

    private static func dimensionTest(_ filters: InboxFilters, _ dimension: InboxFilterDimension, today: Int?) -> Test? {
        let selected = Set(filters.values(for: dimension))
        guard !selected.isEmpty else { return nil }
        let negated = filters.negated.contains(dimension)
        return { item in
            guard let values = item.values(for: dimension, today: today) else { return false }
            return values.contains(where: selected.contains) != negated
        }
    }

    private static func compile(_ filters: InboxFilters, now: Date, calendar: Calendar) -> Compiled {
        let today = InboxDay.number(for: now, calendar: calendar)
        var compiled = Compiled()
        for dimension in InboxFilterDimension.notification {
            if let test = dimensionTest(filters, dimension, today: today) { compiled.notification.append((dimension.rawValue, test)) }
        }
        if let received = filters.received {
            let start = received.start(now: now, calendar: calendar)
            compiled.notification.append(("received", { $0.createdAt >= start }))
        }
        for dimension in InboxFilterDimension.issue {
            if let test = dimensionTest(filters, dimension, today: today) { compiled.issue.append((dimension.rawValue, test)) }
        }
        return compiled
    }

    private static func passes(_ tests: [(key: String, test: Test)], _ item: InboxItem, skipping: String? = nil) -> Bool {
        tests.allSatisfy { $0.key == skipping || $0.test(item) }
    }

    private static func agentMatches(_ item: InboxItem, _ agent: InboxAgentFilter?, _ active: Set<String>) -> Bool {
        guard let agent else { return true }
        guard let issueID = item.issueID else { return false }
        return active.contains(issueID) == (agent == .running)
    }

    /// The rows the inbox shows. The notification dimensions (type, sender,
    /// received) match any notification of an issue, and the issue then shows
    /// as its newest matching one; the issue dimensions ask about the issue.
    public static func visibleRows(
        _ items: [InboxItem], filters: InboxFilters, activeIssueIDs: Set<String> = [], now: Date = Date(),
        calendar: Calendar = .current
    ) -> [InboxItem] {
        let tests = compile(filters, now: now, calendar: calendar)
        var rows: [InboxItem] = []
        for group in groups(items.filter { !$0.archived }) {
            // Snoozed since the list loaded; the server leaves the rest out.
            if let head = group.first, head.isSnoozed(at: now) { continue }
            guard let row = group.first(where: { passes(tests.notification, $0) }), passes(tests.issue, row) else { continue }
            guard !filters.unreadOnly || !row.read, agentMatches(row, filters.agent, activeIssueIDs) else { continue }
            rows.append(row)
        }
        return rows.sorted { $0.rowTime(now: now) > $1.rowTime(now: now) }
    }

    /// Faceted counts for the active list, as the web's `inboxFacetCounts`.
    public static func facetCounts(
        _ items: [InboxItem], filters: InboxFilters, activeIssueIDs: Set<String> = [], now: Date = Date(),
        calendar: Calendar = .current
    ) -> InboxFacetCounts {
        let tests = compile(filters, now: now, calendar: calendar)
        let today = InboxDay.number(for: now, calendar: calendar)
        var counts = InboxFacetCounts()
        let issueFacets: [(InboxFilterDimension, WritableKeyPath<InboxFacetCounts, [String: Int]>)] = [
            (.status, \.statuses), (.priority, \.priorities), (.project, \.projects), (.assignee, \.assignees), (.label, \.labels),
        ]
        let readMatches = { (item: InboxItem) in !filters.unreadOnly || !item.read }
        for group in groups(items.filter { !$0.archived }) {
            guard let head = group.first, !head.isSnoozed(at: now), agentMatches(head, filters.agent, activeIssueIDs) else { continue }
            let issueOK = passes(tests.issue, head)
            if let row = group.first(where: { passes(tests.notification, $0) }) {
                for (dimension, path) in issueFacets where readMatches(row) && passes(tests.issue, row, skipping: dimension.rawValue) {
                    for value in row.values(for: dimension, today: today) ?? [] { counts[keyPath: path][value, default: 0] += 1 }
                }
                if issueOK && !row.read { counts.unread += 1 }
            }
            guard issueOK else { continue }
            for (dimension, path) in [(InboxFilterDimension.type, \InboxFacetCounts.types), (.actor, \.actors)] {
                var seen: Set<String> = []
                for item in group where passes(tests.notification, item, skipping: dimension.rawValue) {
                    for value in item.values(for: dimension, today: today) ?? [] where seen.insert(value).inserted {
                        if readMatches(item) { counts[keyPath: path][value, default: 0] += 1 }
                    }
                }
            }
        }
        return counts
    }
}

/// Snooze choices, as the web's `packages/core/inbox/snooze.ts`.
public enum InboxSnooze {
    public enum Preset: String, CaseIterable, Sendable, Hashable {
        case hours1 = "hours_1"
        case hours3 = "hours_3"
        case days1 = "days_1"
        case days3 = "days_3"
        case weeks1 = "weeks_1"
    }

    public struct Option: Hashable, Sendable {
        public var preset: Preset
        public var until: Date
    }

    /// The server refuses a snooze further out than this.
    public static let maxDays = 366
    /// Where the date picker starts, and where a day-long snooze made at night lands.
    public static let morningHour = 9

    /// Choices for `now`, soonest first. Hours are added as they are; days keep
    /// the clock time in calendar days, except at night (22:00 to 6:00), when
    /// they land at 9:00.
    public static func options(now: Date, calendar: Calendar = .current) -> [Option] {
        let hour = calendar.component(.hour, from: now)
        let night = hour >= 22 || hour < 6
        return Preset.allCases.map { preset in
            let until: Date
            switch preset {
            case .hours1: until = now.addingTimeInterval(3600)
            case .hours3: until = now.addingTimeInterval(3 * 3600)
            case .days1, .days3, .weeks1:
                let days = preset == .days1 ? 1 : preset == .days3 ? 3 : 7
                let later = calendar.date(byAdding: .day, value: days, to: now) ?? now
                until = night ? (calendar.date(bySettingHour: morningHour, minute: 0, second: 0, of: later) ?? later) : later
            }
            return Option(preset: preset, until: until)
        }
    }

    /// The default for the date picker: tomorrow at 9:00.
    public static func defaultPickedTime(now: Date, calendar: Calendar = .current) -> Date {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        return calendar.date(bySettingHour: morningHour, minute: 0, second: 0, of: tomorrow) ?? tomorrow
    }

    /// The latest time the server accepts.
    public static func latest(now: Date) -> Date { now.addingTimeInterval(TimeInterval(maxDays) * 86_400) }

    /// Whether a picked time can be snoozed until: in the future, within the server's limit.
    public static func isValid(_ until: Date, now: Date) -> Bool {
        until > now && until <= latest(now: now)
    }

    /// Calendar days between `now` and `until`, for "today / tomorrow / weekday / date" labels.
    public static func dayDistance(to until: Date, now: Date, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: until)).day ?? 0
    }
}
