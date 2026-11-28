import Foundation

/// A string-backed value the server may extend without notice.
///
/// Multica adds statuses, inbox types and actor kinds over time. Modelling them
/// as closed Swift enums would make one new server value fail the whole
/// response, so each is a struct with well-known constants and a raw string
/// that survives round trips.
public protocol OpenEnum: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible
where RawValue == String {
    init(rawValue: String)
}

extension OpenEnum {
    public init(stringLiteral value: String) { self.init(rawValue: value) }

    public init(from decoder: any Decoder) throws {
        self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public var description: String { rawValue }
}
