import Foundation

// Connecting an agent to a messaging channel, as the web's connect dialog
// does (packages/views/settings/components/channel-connect-dialog.tsx and the
// Lark, WeCom and WeChat authorization steps). Slack, DingTalk, WeCom and
// Telegram take pasted credentials; Lark and WeChat are QR scans; WeCom can
// also be a QR scan when the server has a QR provider.

/// How a channel is connected on this server.
public enum ChannelConnectMethod: Sendable, Equatable {
    /// Paste the bot's credentials into a form.
    case credentials([ChannelCredentialField])
    /// Lark's device flow: the QR arrives with the session.
    case larkScan
    /// WeCom's scan install: the QR arrives on a later status poll.
    case wecomScan
    /// WeChat's login: polled, and may ask for a verification code.
    case weixinScan
}

/// One input of a channel's credentials form.
public struct ChannelCredentialField: Sendable, Hashable, Identifiable {
    /// The request body key.
    public var key: String
    public var label: String
    public var isSecret: Bool
    public var isOptional: Bool

    public var id: String { key }

    public init(key: String, label: String, isSecret: Bool = true, isOptional: Bool = false) {
        self.key = key
        self.label = label
        self.isSecret = isSecret
        self.isOptional = isOptional
    }
}

extension MessagingChannel {
    /// The fields of the credentials form, for the channels that have one.
    public var credentialFields: [ChannelCredentialField] {
        switch self {
        case .slack:
            [
                ChannelCredentialField(key: "bot_token", label: localized("Bot token (xoxb-…)")),
                ChannelCredentialField(key: "app_token", label: localized("App-level token (xapp-…)")),
            ]
        case .dingtalk:
            [
                ChannelCredentialField(key: "client_id", label: localized("AppKey")),
                ChannelCredentialField(key: "client_secret", label: localized("AppSecret")),
            ]
        case .wecom:
            [
                ChannelCredentialField(key: "bot_id", label: localized("Bot ID"), isSecret: false),
                ChannelCredentialField(key: "secret", label: localized("Secret")),
                ChannelCredentialField(key: "bot_name", label: localized("Bot name in chats"), isSecret: false, isOptional: true),
            ]
        case .telegram:
            [ChannelCredentialField(key: "bot_token", label: localized("Bot token from @BotFather"))]
        default: []
        }
    }

    /// The server path that takes pasted credentials, under the workspace.
    var credentialsInstallPath: String? {
        switch self {
        case .slack: "slack/install/byo"
        case .dingtalk: "dingtalk/install/byo"
        case .wecom: "wecom/install/byo"
        case .telegram: "telegram/install"
        default: nil
        }
    }

    /// How this channel connects. WeCom offers both; `preferScan` picks.
    public func connectMethod(scanSupported: Bool, preferScan: Bool = true) -> ChannelConnectMethod {
        switch self {
        case .lark: .larkScan
        case .weixin: .weixinScan
        case .wecom where scanSupported && preferScan: .wecomScan
        default: .credentials(credentialFields)
        }
    }

    /// The multica.ai setup guide for this channel.
    public var setupGuideURL: URL? { URL(string: "https://multica.ai/docs/\(rawValue)-bot-integration") }

    /// Whether the QR is also a link the phone can open in the channel's app,
    /// which is how to scan a code shown on the phone you would scan it with.
    public var qrOpensInApp: Bool { self == .lark }
}

/// What the credentials form sends: trimmed values, optional blanks left out.
public struct ChannelCredentials: Encodable, Sendable, Equatable {
    public var values: [String: String]

    public init(fields: [ChannelCredentialField], values: [String: String]) {
        var body: [String: String] = [:]
        for field in fields {
            let value = (values[field.key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty || !field.isOptional { body[field.key] = value }
        }
        self.values = body
    }

    public static func isComplete(fields: [ChannelCredentialField], values: [String: String]) -> Bool {
        fields.allSatisfy { $0.isOptional || !(values[$0.key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    public func encode(to encoder: any Encoder) throws {
        try values.encode(to: encoder)
    }
}

/// A Lark or WeCom scan session: the begin answer and every status poll.
/// Lark's begin carries the QR; WeCom's arrives on a poll once `pending`.
public struct ChannelInstallSession: Decodable, Sendable, Equatable {
    public var sessionID: String?
    public var status: String
    public var qrCodeURL: String?
    public var expiresInSeconds: Int?
    public var pollIntervalSeconds: Int?
    public var installationID: String?
    public var errorReason: String?
    public var errorMessage: String?

    public init(
        sessionID: String? = nil, status: String = "pending", qrCodeURL: String? = nil, pollIntervalSeconds: Int? = nil,
        installationID: String? = nil, errorReason: String? = nil
    ) {
        self.sessionID = sessionID
        self.status = status
        self.qrCodeURL = qrCodeURL
        self.pollIntervalSeconds = pollIntervalSeconds
        self.installationID = installationID
        self.errorReason = errorReason
    }

    enum CodingKeys: String, CodingKey {
        case status
        case sessionID = "session_id"
        case qrCodeURL = "qr_code_url"
        case expiresInSeconds = "expires_in_seconds"
        case pollIntervalSeconds = "poll_interval_seconds"
        case installationID = "installation_id"
        case errorReason = "error_reason"
        case errorMessage = "error_message"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sessionID = try c.decodeIfPresent(String.self, forKey: .sessionID)
        // Lark's begin has no status: a session that exists is waiting for a scan.
        status = try c.decodeIfPresent(String.self, forKey: .status) ?? "pending"
        qrCodeURL = try c.decodeIfPresent(String.self, forKey: .qrCodeURL)
        expiresInSeconds = try? c.decodeIfPresent(Int.self, forKey: .expiresInSeconds)
        pollIntervalSeconds = try? c.decodeIfPresent(Int.self, forKey: .pollIntervalSeconds)
        installationID = try c.decodeIfPresent(String.self, forKey: .installationID)
        errorReason = try c.decodeIfPresent(String.self, forKey: .errorReason)
        errorMessage = try c.decodeIfPresent(String.self, forKey: .errorMessage)
    }

    /// Still waiting: `creating` (WeCom fetching its QR) or `pending` (waiting for the scan).
    public var isWaiting: Bool { status == "creating" || status == "pending" }
}

/// A WeChat login: polled until the scan is confirmed, and may stop to ask
/// for the code WeChat shows on the phone.
public struct WeixinLogin: Decodable, Sendable, Equatable {
    public var id: String
    public var status: String
    public var qrCodeURL: String?
    public var installationID: String?
    public var expiresAt: String?

    public init(id: String, status: String, qrCodeURL: String? = nil, installationID: String? = nil) {
        self.id = id
        self.status = status
        self.qrCodeURL = qrCodeURL
        self.installationID = installationID
    }

    enum CodingKeys: String, CodingKey {
        case id, status
        case qrCodeURL = "qr_code_url"
        case installationID = "installation_id"
        case expiresAt = "expires_at"
    }

    static let knownStatuses: Set<String> = [
        "wait", "scaned", "scaned_but_redirect", "confirmed", "expired", "verify_code_blocked", "binded_redirect", "cancelled", "error",
    ]

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? ""
        let raw = (try? c.decodeIfPresent(String.self, forKey: .status)) ?? "error"
        qrCodeURL = try? c.decodeIfPresent(String.self, forKey: .qrCodeURL)
        installationID = try? c.decodeIfPresent(String.self, forKey: .installationID)
        expiresAt = try? c.decodeIfPresent(String.self, forKey: .expiresAt)
        // As the web does: an unknown status, or a confirmation without the
        // installation it created, is never read as a successful binding.
        if id.isEmpty || !(Self.knownStatuses.contains(raw) || raw.contains("need_verifycode")) {
            status = "error"
        } else if raw == "confirmed", installationID?.isEmpty ?? true {
            status = "error"
        } else {
            status = raw
        }
    }

    public var needsVerificationCode: Bool { status.contains("need_verifycode") }
    public var isPending: Bool { ["wait", "scaned", "scaned_but_redirect"].contains(status) || needsVerificationCode }
    /// Pending and waiting on the provider rather than on the person.
    public var pollsProvider: Bool { isPending && !needsVerificationCode }
    public var isScanned: Bool { isPending && status != "wait" }
    public var isConfirmed: Bool { status == "confirmed" }
}

extension ChannelInstallSession {
    /// The copy for a terminal error reason; unknown reasons get the generic line.
    public static func message(forErrorReason reason: String?, channel: MessagingChannel) -> String {
        switch reason {
        case "expired": localized("The QR code expired. Get a new one and scan again.")
        case "access_denied": localized("The authorization was declined.")
        case "installation_conflict": localized("This bot is already connected to another agent.")
        case "already_connected": localized("This agent is already connected.")
        case "rate_limited": localized("Too many QR codes were requested. Wait a minute and try again.")
        case "integration_unconfigured": localized("Scanning to connect isn't set up on this server.")
        case "session_lost": localized("The connection session was lost. Get a new code and scan again.")
        case "forbidden": localized("You no longer have permission to connect this agent.")
        case "generate_failed": localized("Couldn't get a QR code. Try again.")
        case "bot_info_failed", "installer_bind_failed", "bind_failed":
            localized("The bot was created but couldn't be linked. Try again.")
        case "lark_protocol_error", "wecom_protocol_error":
            channel == .lark
                ? localized("Lark answered with something unexpected. Try again.")
                : localized("WeCom answered with something unexpected. Try again.")
        default: localized("Something went wrong. Try again.")
        }
    }
}

extension WeixinLogin {
    /// The line under the QR for this status.
    public var statusMessage: String {
        if needsVerificationCode { return localized("Enter the verification code WeChat shows on your phone.") }
        switch status {
        case "confirmed": return localized("Connected to WeChat.")
        case "scaned", "scaned_but_redirect": return localized("Scanned. Confirm the login in WeChat.")
        case "expired": return localized("The QR code expired. Get a new one.")
        case "verify_code_blocked": return localized("Too many wrong codes. Get a new QR code and try again later.")
        case "binded_redirect": return localized("This WeChat account is already connected.")
        case "error", "cancelled": return localized("Something went wrong. Try again.")
        default: return localized("Scan with WeChat to connect this agent.")
        }
    }

    /// A 1–12 digit verification code.
    public static func isValidCode(_ code: String) -> Bool {
        let trimmed = code.trimmingCharacters(in: .whitespaces)
        return (1...12).contains(trimmed.count) && trimmed.allSatisfy(\.isASCII) && trimmed.allSatisfy(\.isNumber)
    }
}
