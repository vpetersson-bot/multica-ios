import Foundation

/// A scalar a payload condition compares against: the server takes strings,
/// numbers and booleans only.
public enum WebhookConditionValue: Hashable, Sendable, Codable {
    case string(String)
    case number(Double)
    case bool(Bool)

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else {
            self = .string(try container.decode(String.self))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        }
    }

    /// The value as JSON would write it: strings quoted, the rest bare.
    public var jsonText: String {
        switch self {
        case .string(let value): Self.quoted(value)
        case .number(let value): Self.numberText(value)
        case .bool(let value): value ? "true" : "false"
        }
    }

    static func numberText(_ value: Double) -> String {
        if value.rounded() == value, abs(value) < 1e15 { return String(Int64(value)) }
        return String(value)
    }

    static func quoted(_ string: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        // Wrapped in an array: top-level fragments aren't portable.
        guard let data = try? encoder.encode([string]), let text = String(data: data, encoding: .utf8) else {
            return "\"\(string)\""
        }
        return String(text.dropFirst().dropLast())
    }
}

public struct WebhookConditionOperator: OpenEnum, CaseIterable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let equals: WebhookConditionOperator = "equals"
    public static let notEquals: WebhookConditionOperator = "not_equals"
    public static let contains: WebhookConditionOperator = "contains"
    public static let isOneOf: WebhookConditionOperator = "in"
    public static let exists: WebhookConditionOperator = "exists"

    public static let allCases: [WebhookConditionOperator] = [.equals, .notEquals, .contains, .isOneOf, .exists]
}

/// Tests one field of a webhook body. `path` walks objects with dots;
/// numeric segments index arrays and `*` matches any element.
public struct WebhookPayloadCondition: Codable, Hashable, Sendable {
    public var path: String
    public var op: WebhookConditionOperator
    public var value: WebhookConditionValue?
    public var values: [WebhookConditionValue]?
    public var ignoreCase: Bool

    public init(
        path: String, op: WebhookConditionOperator, value: WebhookConditionValue? = nil, values: [WebhookConditionValue]? = nil,
        ignoreCase: Bool = false
    ) {
        self.path = path
        self.op = op
        self.value = value
        self.values = values
        self.ignoreCase = ignoreCase
    }

    enum CodingKeys: String, CodingKey {
        case path, op, value, values
        case ignoreCase = "ignore_case"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        path = try c.decodeIfPresent(String.self, forKey: .path) ?? ""
        op = try c.decodeIfPresent(WebhookConditionOperator.self, forKey: .op) ?? .equals
        value = try? c.decodeIfPresent(WebhookConditionValue.self, forKey: .value)
        values = try? c.decodeIfPresent([WebhookConditionValue].self, forKey: .values)
        ignoreCase = (try? c.decodeIfPresent(Bool.self, forKey: .ignoreCase)) ?? false
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(path, forKey: .path)
        try c.encode(op, forKey: .op)
        try c.encodeIfPresent(value, forKey: .value)
        if let values, !values.isEmpty { try c.encode(values, forKey: .values) }
        if ignoreCase { try c.encode(true, forKey: .ignoreCase) }
    }

    /// The compared value as shown in a summary: strings quoted.
    public var valueText: String {
        if op == .isOneOf { return (values ?? []).map(\.jsonText).joined(separator: ", ") }
        return value?.jsonText ?? ""
    }
}

/// Which webhook events start a run: an event name, optionally narrowed to
/// some actions and to payloads where every condition holds.
public struct WebhookEventFilter: Codable, Hashable, Sendable {
    public var event: String
    public var actions: [String]
    public var conditions: [WebhookPayloadCondition]

    public init(event: String, actions: [String] = [], conditions: [WebhookPayloadCondition] = []) {
        self.event = event
        self.actions = actions
        self.conditions = conditions
    }

    enum CodingKeys: String, CodingKey { case event, actions, conditions }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        event = try c.decodeIfPresent(String.self, forKey: .event) ?? ""
        actions = ((try? c.decodeIfPresent([String].self, forKey: .actions)) ?? nil) ?? []
        conditions = ((try? c.decodeIfPresent([WebhookPayloadCondition].self, forKey: .conditions)) ?? nil) ?? []
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(event, forKey: .event)
        if !actions.isEmpty { try c.encode(actions, forKey: .actions) }
        if !conditions.isEmpty { try c.encode(conditions, forKey: .conditions) }
    }

    /// One line for a trigger row: `pull_request opened, closed · 2 conditions`.
    public var summary: String {
        var parts = [event]
        if !actions.isEmpty { parts[0] += " " + actions.joined(separator: ", ") }
        if conditions.count == 1 {
            parts.append(localized("1 condition"))
        } else if conditions.count > 1 {
            parts.append(localized("\(conditions.count) conditions"))
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Editing

/// The server's limits on payload conditions, mirrored so the editor never
/// builds a rule the API rejects.
public enum WebhookConditionLimits {
    public static let conditionsPerRule = 20
    public static let pathLength = 256
    public static let values = 100
}

/// What is wrong with a field, shown once a save was attempted.
public enum WebhookFilterFieldError: Hashable, Sendable {
    case eventRequired
    case pathRequired
    case pathInvalid
    case valueRequired
    case tooManyValues
}

/// A condition as typed, which may not be valid yet.
public struct WebhookConditionDraft: Hashable, Sendable, Identifiable {
    public var id = UUID()
    public var path: String
    public var op: WebhookConditionOperator
    public var value: String
    public var ignoreCase: Bool

    public init(path: String = "", op: WebhookConditionOperator = .equals, value: String = "", ignoreCase: Bool = false) {
        self.path = path
        self.op = op
        self.value = value
        self.ignoreCase = ignoreCase
    }

    public init(_ condition: WebhookPayloadCondition) {
        let text: String =
            switch condition.op {
            case .exists: ""
            case .isOneOf: (condition.values ?? []).map { WebhookFilterText.text(for: $0, inList: true) }.joined(separator: ", ")
            default: condition.value.map { WebhookFilterText.text(for: $0) } ?? ""
            }
        self.init(path: condition.path, op: condition.op, value: text, ignoreCase: condition.ignoreCase)
    }

    public var pathError: WebhookFilterFieldError? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .pathRequired }
        if trimmed.split(separator: ".", omittingEmptySubsequences: false).contains(where: \.isEmpty)
            || trimmed.count > WebhookConditionLimits.pathLength
        {
            return .pathInvalid
        }
        return nil
    }

    public var valueError: WebhookFilterFieldError? {
        switch op {
        case .exists: return nil
        case .isOneOf:
            let values = WebhookFilterText.splitValues(value)
            if values.isEmpty { return .valueRequired }
            return values.count > WebhookConditionLimits.values ? .tooManyValues : nil
        default:
            return value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .valueRequired : nil
        }
    }

    /// The condition this draft saves as, or nil while it can't be one.
    public var condition: WebhookPayloadCondition? {
        guard pathError == nil, valueError == nil else { return nil }
        let path = path.trimmingCharacters(in: .whitespacesAndNewlines)
        switch op {
        case .exists:
            return WebhookPayloadCondition(path: path, op: .exists)
        case .isOneOf:
            return WebhookPayloadCondition(
                path: path, op: op, values: WebhookFilterText.splitValues(value).map(WebhookFilterText.parse),
                ignoreCase: ignoreCase)
        case .contains:
            // `contains` takes text only; a typed 42 means the text "42".
            let parsed = WebhookFilterText.parse(value)
            let text: String
            if case .string(let string) = parsed {
                text = string
            } else {
                text = value.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return WebhookPayloadCondition(path: path, op: op, value: .string(text), ignoreCase: ignoreCase)
        default:
            return WebhookPayloadCondition(path: path, op: op, value: WebhookFilterText.parse(value), ignoreCase: ignoreCase)
        }
    }
}

/// A rule as typed: an event, a comma-separated action list and conditions.
public struct WebhookEventFilterDraft: Hashable, Sendable, Identifiable {
    public var id = UUID()
    public var event: String
    public var actions: String
    public var conditions: [WebhookConditionDraft]

    public init(event: String = "", actions: String = "", conditions: [WebhookConditionDraft] = []) {
        self.event = event
        self.actions = actions
        self.conditions = conditions
    }

    public init(_ filter: WebhookEventFilter) {
        self.init(
            event: filter.event, actions: filter.actions.joined(separator: ", "),
            conditions: filter.conditions.map(WebhookConditionDraft.init))
    }

    public var eventError: WebhookFilterFieldError? {
        event.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .eventRequired : nil
    }

    public var isValid: Bool {
        eventError == nil && conditions.allSatisfy { $0.pathError == nil && $0.valueError == nil }
    }

    public var filter: WebhookEventFilter {
        WebhookEventFilter(
            event: event.trimmingCharacters(in: .whitespacesAndNewlines),
            actions: actions.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty },
            conditions: conditions.compactMap(\.condition))
    }

    public static func drafts(from filters: [WebhookEventFilter]) -> [WebhookEventFilterDraft] {
        filters.map(WebhookEventFilterDraft.init)
    }

    /// The filters to save, or nil while any rule is incomplete: an
    /// incomplete row blocks the save rather than being dropped.
    public static func resolve(_ drafts: [WebhookEventFilterDraft]) -> [WebhookEventFilter]? {
        guard drafts.allSatisfy(\.isValid) else { return nil }
        return drafts.map(\.filter)
    }
}

/// Reading and writing condition values as text, as the web editor does.
public enum WebhookFilterText {
    /// Reads a JSON scalar (`true`, `42`, `"42"`) and falls back to plain
    /// text, so `main` and `"main"` both mean the string main.
    public static func parse(_ raw: String) -> WebhookConditionValue {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "true" { return .bool(true) }
        if trimmed == "false" { return .bool(false) }
        if isJSONNumber(trimmed), let number = Double(trimmed), number.isFinite { return .number(number) }
        if trimmed.hasPrefix("\""), let data = "[\(trimmed)]".data(using: .utf8),
            let decoded = try? JSONDecoder().decode([String].self, from: data), decoded.count == 1
        {
            return .string(decoded[0])
        }
        return .string(trimmed)
    }

    /// Writes a stored value back the way it would have to be typed to come
    /// out the same. Strings stay bare unless bare text would read as another
    /// type, be trimmed, be empty, or split in two inside an "is one of" list.
    public static func text(for value: WebhookConditionValue, inList: Bool = false) -> String {
        guard case .string(let string) = value else { return value.jsonText }
        let readsBack =
            !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && parse(string) == value
            && !(inList && string.contains(","))
        return readsBack ? string : value.jsonText
    }

    /// Splits an "is one of" list at its commas, except commas inside a
    /// quoted value (`"fix, docs"`).
    public static func splitValues(_ raw: String) -> [String] {
        let chars = Array(raw)
        var values: [String] = []
        var from = 0
        while true {
            var start = from
            while start < chars.count, chars[start].isWhitespace { start += 1 }
            var scanFrom = start
            if start < chars.count, chars[start] == "\"" {
                var i = start + 1
                while i < chars.count, chars[i] != "\"" { i += chars[i] == "\\" ? 2 : 1 }
                if i < chars.count { scanFrom = i + 1 }
            }
            var comma: Int?
            var j = scanFrom
            while j < chars.count {
                if chars[j] == "," {
                    comma = j
                    break
                }
                j += 1
            }
            let end = comma ?? chars.count
            let value = start < end ? String(chars[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
            if !value.isEmpty { values.append(value) }
            guard let comma else { return values }
            from = comma + 1
        }
    }

    /// JSON's number grammar: no leading `+`, zeros or bare dots.
    static func isJSONNumber(_ text: String) -> Bool {
        var chars = Substring(text)
        if chars.first == "-" { chars = chars.dropFirst() }
        let integer = chars.prefix { $0.isASCII && $0.isNumber }
        guard !integer.isEmpty, integer == "0" || integer.first != "0" else { return false }
        chars = chars.dropFirst(integer.count)
        if chars.first == "." {
            let fraction = chars.dropFirst().prefix { $0.isASCII && $0.isNumber }
            guard !fraction.isEmpty else { return false }
            chars = chars.dropFirst(1 + fraction.count)
        }
        if chars.first == "e" || chars.first == "E" {
            chars = chars.dropFirst()
            if chars.first == "+" || chars.first == "-" { chars = chars.dropFirst() }
            let exponent = chars.prefix { $0.isASCII && $0.isNumber }
            guard !exponent.isEmpty else { return false }
            chars = chars.dropFirst(exponent.count)
        }
        return chars.isEmpty
    }
}
