import Foundation

/// A schedule trigger in structured form, the model behind the schedule
/// editor. Converts to and from the five-field cron expression the server
/// stores; anything the structured form can't express stays `custom` and
/// round-trips verbatim.
public struct AutopilotSchedule: Hashable, Sendable {
    public enum Repeat: String, CaseIterable, Hashable, Sendable {
        case daily, weekly, monthly, hourly, minutes, custom
    }

    public var repeats: Repeat
    public var hour: Int
    public var minute: Int
    /// Cron day-of-week numbers, 0 = Sunday.
    public var weekdays: Set<Int>
    public var dayOfMonth: Int
    /// Hours for `hourly`, minutes for `minutes`.
    public var interval: Int
    public var customCron: String
    /// IANA time zone the schedule is read in.
    public var timezone: String

    public init(
        repeats: Repeat = .daily, hour: Int = 9, minute: Int = 0, weekdays: Set<Int> = [1, 2, 3, 4, 5], dayOfMonth: Int = 1,
        interval: Int = 1, customCron: String = "", timezone: String = TimeZone.current.identifier
    ) {
        self.repeats = repeats
        self.hour = hour
        self.minute = minute
        self.weekdays = weekdays
        self.dayOfMonth = dayOfMonth
        self.interval = interval
        self.customCron = customCron
        self.timezone = timezone
    }

    /// Every day at 09:00 in the device's time zone, like the web default.
    public static var `default`: AutopilotSchedule { AutopilotSchedule() }

    // MARK: Cron

    /// The five cron fields, without a time-zone prefix.
    public var cronFields: String {
        switch repeats {
        case .daily: return "\(minute) \(hour) * * *"
        case .weekly:
            let days = weekdays.isEmpty ? "1" : Self.dayField(weekdays)
            return "\(minute) \(hour) * * \(days)"
        case .monthly: return "\(minute) \(hour) \(dayOfMonth) * *"
        case .hourly: return interval <= 1 ? "\(minute) * * * *" : "\(minute) */\(interval) * * *"
        case .minutes: return interval <= 1 ? "* * * * *" : "*/\(interval) * * * *"
        case .custom: return customCron.trimmingCharacters(in: .whitespaces)
        }
    }

    /// What the server stores: the fields with a `TZ=` prefix, as the web
    /// client writes them. A custom expression that already names a zone is kept as is.
    public var cronExpression: String {
        let fields = cronFields
        if fields.isEmpty || fields.hasPrefix("TZ=") || fields.hasPrefix("CRON_TZ=") || timezone.isEmpty
            || timezone.contains(" ")
        {
            return fields
        }
        return "TZ=\(timezone) \(fields)"
    }

    public var isValid: Bool {
        switch repeats {
        case .daily, .monthly: return (0...23).contains(hour) && (0...59).contains(minute) && (1...31).contains(dayOfMonth)
        case .weekly: return !weekdays.isEmpty && (0...23).contains(hour) && (0...59).contains(minute)
        case .hourly: return (1...23).contains(interval) && (0...59).contains(minute)
        case .minutes: return (1...59).contains(interval)
        case .custom:
            let fields = Self.stripZone(customCron).fields
            return fields.split(separator: " ").count == 5 || fields.hasPrefix("@")
        }
    }

    /// Reads a stored expression. The zone comes from a `TZ=` prefix when
    /// present, else from the trigger's `timezone` column.
    public init(cron: String, timezone: String?) {
        let (zone, fields) = Self.stripZone(cron)
        self.init(timezone: zone ?? timezone ?? TimeZone.current.identifier)
        let parts = fields.split(separator: " ").map(String.init)
        guard parts.count == 5, parts[3] == "*" else {
            setCustom(fields)
            return
        }
        let (m, h, dom, dow) = (parts[0], parts[1], parts[2], parts[4])
        if let minute = Int(m), let hour = Int(h), (0...59).contains(minute), (0...23).contains(hour) {
            self.minute = minute
            self.hour = hour
            if dom == "*", dow == "*" {
                repeats = .daily
            } else if dom == "*", let days = Self.parseDays(dow) {
                repeats = .weekly
                weekdays = days
            } else if dow == "*", let day = Int(dom), (1...31).contains(day) {
                repeats = .monthly
                dayOfMonth = day
            } else {
                setCustom(fields)
            }
            return
        }
        guard dom == "*", dow == "*" else {
            setCustom(fields)
            return
        }
        if let minute = Int(m), (0...59).contains(minute), let step = Self.step(h, max: 23) {
            repeats = .hourly
            self.minute = minute
            interval = step
        } else if h == "*", let step = Self.step(m, max: 59) {
            repeats = .minutes
            interval = step
        } else {
            setCustom(fields)
        }
    }

    private mutating func setCustom(_ fields: String) {
        repeats = .custom
        customCron = fields
    }

    static func stripZone(_ cron: String) -> (zone: String?, fields: String) {
        let trimmed = cron.trimmingCharacters(in: .whitespaces)
        for prefix in ["TZ=", "CRON_TZ="] where trimmed.hasPrefix(prefix) {
            let rest = trimmed.dropFirst(prefix.count)
            guard let space = rest.firstIndex(of: " ") else { return (nil, trimmed) }
            return (String(rest[..<space]), rest[space...].trimmingCharacters(in: .whitespaces))
        }
        return (nil, trimmed)
    }

    /// `*` → 1, `*/N` → N.
    private static func step(_ field: String, max: Int) -> Int? {
        if field == "*" { return 1 }
        guard field.hasPrefix("*/"), let n = Int(field.dropFirst(2)), (1...max).contains(n) else { return nil }
        return n
    }

    /// `1-5`, `1,3,5`, `0-2,4`; `7` is Sunday too.
    static func parseDays(_ field: String) -> Set<Int>? {
        var days: Set<Int> = []
        for part in field.split(separator: ",") {
            let bounds = part.split(separator: "-").map { Int($0) }
            switch bounds.count {
            case 1:
                guard let day = bounds[0], (0...7).contains(day) else { return nil }
                days.insert(day % 7)
            case 2:
                guard let lo = bounds[0], let hi = bounds[1], (0...7).contains(lo), (0...7).contains(hi), lo <= hi else { return nil }
                for day in lo...hi { days.insert(day % 7) }
            default: return nil
            }
        }
        return days.isEmpty ? nil : days
    }

    /// Collapses consecutive days into ranges, as the web client does: `1-5`, `0-2,4`.
    static func dayField(_ days: Set<Int>) -> String {
        let sorted = days.sorted()
        var parts: [String] = []
        var index = 0
        while index < sorted.count {
            var end = index
            while end + 1 < sorted.count, sorted[end + 1] == sorted[end] + 1 { end += 1 }
            parts.append(end == index ? "\(sorted[index])" : "\(sorted[index])-\(sorted[end])")
            index = end + 1
        }
        return parts.joined(separator: ",")
    }

    // MARK: Readback

    /// Plain-language summary, e.g. "Mon–Fri at 09:00".
    public func summary(calendar: Calendar = .current) -> String {
        let time = String(format: "%02d:%02d", hour, minute)
        switch repeats {
        case .daily: return localized("Every day at \(time)")
        case .weekly:
            let days = Self.dayList(weekdays, calendar: calendar)
            return localized("\(days) at \(time)")
        case .monthly: return localized("Monthly on day \(dayOfMonth) at \(time)")
        case .hourly:
            let at = String(format: ":%02d", minute)
            return interval <= 1 ? localized("Every hour at \(at)") : localized("Every \(interval) hours at \(at)")
        case .minutes:
            return interval <= 1 ? localized("Every minute") : localized("Every \(interval) minutes")
        case .custom: return localized("Cron: \(customCron)")
        }
    }

    /// Runs of three or more days read as a range ("Mon–Fri"); the rest are listed.
    static func dayList(_ days: Set<Int>, calendar: Calendar) -> String {
        if days.count == 7 { return localized("Every day") }
        let names = calendar.shortWeekdaySymbols
        let sorted = days.sorted()
        var parts: [String] = []
        var index = 0
        while index < sorted.count {
            var end = index
            while end + 1 < sorted.count, sorted[end + 1] == sorted[end] + 1 { end += 1 }
            if end - index >= 2 {
                parts.append("\(names[sorted[index]])–\(names[sorted[end]])")
            } else {
                for i in index...end { parts.append(names[sorted[i]]) }
            }
            index = end + 1
        }
        return parts.joined(separator: ", ")
    }
}
