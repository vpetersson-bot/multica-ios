import Foundation

extension JSONDecoder {
    /// The decoder every Multica response goes through.
    ///
    /// The server emits RFC 3339 timestamps with and without fractional
    /// seconds, so dates are parsed by `MulticaDateParser` instead of the
    /// stock `.iso8601` strategy, which rejects fractional seconds.
    public static var multica: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            guard let date = MulticaDateParser.parse(string) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unrecognised date: \(string)")
            }
            return date
        }
        return decoder
    }
}

extension JSONEncoder {
    public static var multica: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(MulticaDateParser.format(date))
        }
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}

public enum MulticaDateParser {
    public static func parse(_ string: String) -> Date? {
        if let date = try? Date(string, strategy: fractional) { return date }
        if let date = try? Date(string, strategy: whole) { return date }
        if let date = try? Date(string, strategy: dayOnly) { return date }
        return nil
    }

    public static func format(_ date: Date) -> String {
        date.formatted(fractional)
    }

    private static let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let whole = Date.ISO8601FormatStyle()
    private static let dayOnly = Date.ISO8601FormatStyle().year().month().day()
}
