import Foundation

/// One server push from `/ws`, e.g. `issue:updated` or `inbox:new`.
public struct RealtimeEvent: Sendable, Hashable {
    public var type: String
    public var payload: JSONValue?
    public var actorID: String?
    /// The raw `payload` bytes, for decoding into a concrete model.
    public var payloadData: Data?

    public init(type: String, payload: JSONValue? = nil, actorID: String? = nil, payloadData: Data? = nil) {
        self.type = type
        self.payload = payload
        self.actorID = actorID
        self.payloadData = payloadData
    }

    /// The domain before the colon: `issue` for `issue:updated`.
    public var domain: Substring { type.split(separator: ":", maxSplits: 1).first ?? Substring(type) }

    public func decodePayload<T: Decodable>(_ type: T.Type, at key: String? = nil) -> T? {
        guard let payloadData else { return nil }
        let decoder = JSONDecoder.multica
        if let key {
            guard let object = try? decoder.decode([String: JSONValue].self, from: payloadData),
                let nested = object[key],
                let nestedData = try? JSONEncoder().encode(nested)
            else { return nil }
            return try? decoder.decode(T.self, from: nestedData)
        }
        return try? decoder.decode(T.self, from: payloadData)
    }

    static func parse(_ text: String) -> RealtimeEvent? {
        guard let data = text.data(using: .utf8),
            let object = try? JSONDecoder().decode([String: JSONValue].self, from: data),
            case .string(let type)? = object["type"], !type.isEmpty
        else { return nil }
        let payload = object["payload"]
        let payloadData = payload.flatMap { try? JSONEncoder().encode($0) }
        return RealtimeEvent(type: type, payload: payload, actorID: object["actor_id"]?.stringValue, payloadData: payloadData)
    }
}

/// Reconnect delays with "full jitter": a random delay up to an exponential
/// ceiling (1 s, 2 s, 4 s … capped at 30 s), as the official clients do, so a
/// server restart doesn't get every phone reconnecting in lockstep.
public struct ReconnectBackoff: Sendable {
    public var base: Duration = .seconds(1)
    public var cap: Duration = .seconds(30)
    public var maxExponent = 6

    public init() {}

    public func ceiling(forAttempt attempt: Int) -> Duration {
        let exponent = min(max(attempt, 1), maxExponent)
        let candidate = base * (1 << exponent)
        return min(candidate, cap)
    }

    public func delay(forAttempt attempt: Int, random: Double = .random(in: 0..<1)) -> Duration {
        ceiling(forAttempt: attempt) * random
    }
}
