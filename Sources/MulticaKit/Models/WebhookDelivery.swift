import Foundation

public struct WebhookDeliveryStatus: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let queued: WebhookDeliveryStatus = "queued"
    public static let dispatched: WebhookDeliveryStatus = "dispatched"
    /// Refused before a run, e.g. a bad signature.
    public static let rejected: WebhookDeliveryStatus = "rejected"
    /// Received but filtered out, or the autopilot was paused.
    public static let ignored: WebhookDeliveryStatus = "ignored"
    public static let failed: WebhookDeliveryStatus = "failed"
}

public struct WebhookSignatureStatus: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let notRequired: WebhookSignatureStatus = "not_required"
    public static let valid: WebhookSignatureStatus = "valid"
    public static let invalid: WebhookSignatureStatus = "invalid"
    public static let missing: WebhookSignatureStatus = "missing"
}

/// Why an ignored delivery's payload didn't match: the condition that failed
/// and what the payload held at its path.
public struct WebhookPayloadConditionFailure: Codable, Hashable, Sendable {
    public var filterIndex: Int
    public var conditionIndex: Int
    public var condition: WebhookPayloadCondition
    public var actualValues: [String]
    public var missing: Bool
    public var truncated: Bool

    enum CodingKeys: String, CodingKey {
        case condition, missing, truncated
        case filterIndex = "filter_index"
        case conditionIndex = "condition_index"
        case actualValues = "actual_values"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        filterIndex = (try? c.decodeIfPresent(Int.self, forKey: .filterIndex)) ?? 0
        conditionIndex = (try? c.decodeIfPresent(Int.self, forKey: .conditionIndex)) ?? 0
        condition = try c.decode(WebhookPayloadCondition.self, forKey: .condition)
        actualValues = ((try? c.decodeIfPresent([String].self, forKey: .actualValues)) ?? nil) ?? []
        missing = (try? c.decodeIfPresent(Bool.self, forKey: .missing)) ?? false
        truncated = (try? c.decodeIfPresent(Bool.self, forKey: .truncated)) ?? false
    }
}

/// One request received on an autopilot's webhook URL. The list endpoint
/// leaves out the bodies and headers; the detail endpoint includes them.
public struct WebhookDelivery: Decodable, Hashable, Sendable, Identifiable {
    public var id: String
    public var autopilotID: String
    public var triggerID: String
    public var provider: String
    public var event: String
    public var dedupeKey: String?
    public var dedupeSource: String?
    public var signatureStatus: WebhookSignatureStatus
    public var status: WebhookDeliveryStatus
    public var attemptCount: Int
    public var dispatchAttempts: Int
    public var availableAt: Date?
    public var contentType: String?
    public var responseStatus: Int?
    public var autopilotRunID: String?
    public var replayedFromDeliveryID: String?
    public var error: String?
    public var reasonCode: String?
    public var payloadConditionFailure: WebhookPayloadConditionFailure?
    public var receivedAt: Date?
    public var lastAttemptAt: Date?
    public var createdAt: Date?
    /// Detail only. Pretty-printed when the server sends an object.
    public var selectedHeaders: String?
    public var rawBody: String?
    public var responseBody: String?

    public init(
        id: String, autopilotID: String, triggerID: String = "", provider: String = "generic", event: String = "",
        signatureStatus: WebhookSignatureStatus = .notRequired, status: WebhookDeliveryStatus = .dispatched,
        attemptCount: Int = 1, receivedAt: Date? = nil, rawBody: String? = nil
    ) {
        self.id = id
        self.autopilotID = autopilotID
        self.triggerID = triggerID
        self.provider = provider
        self.event = event
        self.signatureStatus = signatureStatus
        self.status = status
        self.attemptCount = attemptCount
        self.dispatchAttempts = 0
        self.receivedAt = receivedAt
        self.rawBody = rawBody
    }

    /// When it arrived, falling back to when the row was written.
    public var date: Date? { receivedAt ?? createdAt }

    /// Whether the body and headers are here (the detail answer).
    public var hasDetail: Bool { rawBody != nil || selectedHeaders != nil || responseBody != nil }

    /// Why it may not be replayed, mirroring the server's rule; nil when it may.
    /// A queued delivery is still being dispatched, so a replay would race it.
    public var replayBlocker: ReplayBlocker? {
        if signatureStatus == .invalid { return .invalidSignature }
        if status == .rejected { return .rejected }
        if status == .queued { return .queued }
        return nil
    }

    public enum ReplayBlocker: Sendable, Equatable {
        case invalidSignature, rejected, queued
    }

    /// The code for an ignored delivery; older servers kept it in `error`.
    public var ignoreReasonCode: String? {
        guard status == .ignored else { return nil }
        return reasonCode ?? error
    }

    enum CodingKeys: String, CodingKey {
        case id, provider, event, status, error
        case autopilotID = "autopilot_id"
        case triggerID = "trigger_id"
        case dedupeKey = "dedupe_key"
        case dedupeSource = "dedupe_source"
        case signatureStatus = "signature_status"
        case attemptCount = "attempt_count"
        case dispatchAttempts = "dispatch_attempts"
        case availableAt = "available_at"
        case contentType = "content_type"
        case responseStatus = "response_status"
        case autopilotRunID = "autopilot_run_id"
        case replayedFromDeliveryID = "replayed_from_delivery_id"
        case reasonCode = "reason_code"
        case payloadConditionFailure = "payload_condition_failure"
        case receivedAt = "received_at"
        case lastAttemptAt = "last_attempt_at"
        case createdAt = "created_at"
        case selectedHeaders = "selected_headers"
        case rawBody = "raw_body"
        case responseBody = "response_body"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func string(_ key: CodingKeys) -> String? {
            ((try? c.decodeIfPresent(String.self, forKey: key)) ?? nil).flatMap { $0.isEmpty ? nil : $0 }
        }
        // Unset timestamps arrive as "".
        func date(_ key: CodingKeys) -> Date? { (try? c.decodeIfPresent(Date.self, forKey: key)) ?? nil }
        id = try c.decode(String.self, forKey: .id)
        autopilotID = string(.autopilotID) ?? ""
        triggerID = string(.triggerID) ?? ""
        provider = string(.provider) ?? ""
        event = string(.event) ?? ""
        dedupeKey = string(.dedupeKey)
        dedupeSource = string(.dedupeSource)
        signatureStatus = WebhookSignatureStatus(rawValue: string(.signatureStatus) ?? "not_required")
        status = WebhookDeliveryStatus(rawValue: string(.status) ?? "queued")
        attemptCount = ((try? c.decodeIfPresent(Int.self, forKey: .attemptCount)) ?? nil) ?? 0
        dispatchAttempts = ((try? c.decodeIfPresent(Int.self, forKey: .dispatchAttempts)) ?? nil) ?? 0
        availableAt = date(.availableAt)
        contentType = string(.contentType)
        responseStatus = (try? c.decodeIfPresent(Int.self, forKey: .responseStatus)) ?? nil
        autopilotRunID = string(.autopilotRunID)
        replayedFromDeliveryID = string(.replayedFromDeliveryID)
        error = string(.error)
        reasonCode = string(.reasonCode)
        payloadConditionFailure = (try? c.decodeIfPresent(WebhookPayloadConditionFailure.self, forKey: .payloadConditionFailure)) ?? nil
        receivedAt = date(.receivedAt)
        lastAttemptAt = date(.lastAttemptAt)
        createdAt = date(.createdAt)
        if let headers = (try? c.decodeIfPresent(JSONValue.self, forKey: .selectedHeaders)) ?? nil, headers != .null {
            selectedHeaders = Self.prettyJSON(headers)
        }
        rawBody = (try? c.decodeIfPresent(String.self, forKey: .rawBody)) ?? nil
        responseBody = (try? c.decodeIfPresent(String.self, forKey: .responseBody)) ?? nil
    }

    static func prettyJSON(_ value: JSONValue) -> String? {
        if case .object(let fields) = value, fields.isEmpty { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

public struct WebhookDeliveryList: Decodable, Sendable {
    public var deliveries: [WebhookDelivery]
    public var total: Int

    enum CodingKeys: String, CodingKey { case deliveries, total }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // One unreadable row shouldn't cost the list.
        let rows = (try? c.decodeIfPresent([FailableDelivery].self, forKey: .deliveries)) ?? []
        deliveries = rows.compactMap(\.value)
        total = (try? c.decodeIfPresent(Int.self, forKey: .total)) ?? deliveries.count
    }

    private struct FailableDelivery: Decodable {
        var value: WebhookDelivery?
        init(from decoder: any Decoder) throws { value = try? WebhookDelivery(from: decoder) }
    }
}
