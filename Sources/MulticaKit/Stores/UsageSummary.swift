import Foundation

/// Cost and tokens for one day, agent, model or hour.
public struct UsagePoint: Hashable, Sendable, Identifiable {
    public var key: String
    public var cost: Double
    public var tokens: Int
    public var inputTokens: Int
    public var outputTokens: Int
    public var cacheTokens: Int
    public var tasks: Int

    public var id: String { key }

    public init(
        key: String, cost: Double = 0, tokens: Int = 0, inputTokens: Int = 0, outputTokens: Int = 0, cacheTokens: Int = 0, tasks: Int = 0
    ) {
        self.key = key
        self.cost = cost
        self.tokens = tokens
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheTokens = cacheTokens
        self.tasks = tasks
    }

    mutating func add(_ row: UsageRow) {
        cost += row.estimatedCost
        tokens += row.totalTokens
        inputTokens += row.inputTokens
        outputTokens += row.outputTokens
        cacheTokens += row.cacheReadTokens + row.cacheWriteTokens
        tasks += row.taskCount
    }
}

/// Folds usage rows into the series the charts draw, the way the web
/// dashboard aggregates them.
public enum UsageSummary {
    public static func total(_ rows: [UsageRow]) -> UsagePoint {
        var point = UsagePoint(key: "total")
        for row in rows { point.add(row) }
        return point
    }

    /// One point per calendar day over the window, oldest first, empty days included.
    public static func daily(_ rows: [UsageRow], days: Int, today: Date = Date(), timeZone: TimeZone = .current) -> [UsagePoint] {
        var byDate: [String: UsagePoint] = [:]
        for row in rows {
            guard let date = row.date else { continue }
            let key = String(date.prefix(10))
            byDate[key, default: UsagePoint(key: key)].add(row)
        }
        return dayKeys(days: days, today: today, timeZone: timeZone).map { byDate[$0] ?? UsagePoint(key: $0) }
    }

    /// Most expensive first; ties by tokens.
    public static func byAgent(_ rows: [UsageRow]) -> [UsagePoint] { grouped(rows) { $0.agentID ?? "" } }

    public static func byModel(_ rows: [UsageRow]) -> [UsagePoint] { grouped(rows) { $0.model.isEmpty ? "unknown" : $0.model } }

    /// Hours 0–23, empty hours included.
    public static func byHour(_ rows: [UsageRow]) -> [UsagePoint] {
        var hours = (0..<24).map { UsagePoint(key: String($0)) }
        for row in rows {
            guard let hour = row.hour, (0..<24).contains(hour) else { continue }
            hours[hour].add(row)
        }
        return hours
    }

    /// `yyyy-MM-dd` for the last `days` days ending today, oldest first.
    public static func dayKeys(days: Int, today: Date, timeZone: TimeZone) -> [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let start = calendar.startOfDay(for: today)
        return (0..<max(days, 0)).reversed().compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: start).map(formatter.string(from:))
        }
    }

    private static func grouped(_ rows: [UsageRow], key: (UsageRow) -> String) -> [UsagePoint] {
        var groups: [String: UsagePoint] = [:]
        for row in rows {
            let k = key(row)
            groups[k, default: UsagePoint(key: k)].add(row)
        }
        return groups.values.sorted { lhs, rhs in
            if lhs.cost != rhs.cost { return lhs.cost > rhs.cost }
            if lhs.tokens != rhs.tokens { return lhs.tokens > rhs.tokens }
            return lhs.key < rhs.key
        }
    }
}

/// The time windows the dashboards offer.
public enum UsageWindow: Int, CaseIterable, Hashable, Sendable {
    case week = 7
    case month = 30
    case quarter = 90

    public var days: Int { rawValue }
}
