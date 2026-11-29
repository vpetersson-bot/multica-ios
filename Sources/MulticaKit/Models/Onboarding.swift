import Foundation

// First-run onboarding, invitations and invite links, as the web app's
// onboarding flow uses them (packages/core/onboarding, packages/views/onboarding).

/// The optional "about you" answers (`PATCH /api/me/onboarding`).
public struct OnboardingQuestionnaire: Codable, Hashable, Sendable {
    public var source: [String]
    public var sourceOther: String?
    public var sourceSkipped: Bool
    public var role: String?
    public var roleOther: String?
    public var roleSkipped: Bool
    public var useCase: [String]
    public var useCaseOther: String?
    public var useCaseSkipped: Bool
    /// The questionnaire revision the answers belong to.
    public var version: Int

    public init(
        source: [String] = [], sourceOther: String? = nil, sourceSkipped: Bool = false, role: String? = nil,
        roleOther: String? = nil, roleSkipped: Bool = false, useCase: [String] = [], useCaseOther: String? = nil,
        useCaseSkipped: Bool = false, version: Int = 1
    ) {
        self.source = source
        self.sourceOther = sourceOther
        self.sourceSkipped = sourceSkipped
        self.role = role
        self.roleOther = roleOther
        self.roleSkipped = roleSkipped
        self.useCase = useCase
        self.useCaseOther = useCaseOther
        self.useCaseSkipped = useCaseSkipped
        self.version = version
    }

    enum CodingKeys: String, CodingKey {
        case source, role, version
        case sourceOther = "source_other"
        case sourceSkipped = "source_skipped"
        case roleOther = "role_other"
        case roleSkipped = "role_skipped"
        case useCase = "use_case"
        case useCaseOther = "use_case_other"
        case useCaseSkipped = "use_case_skipped"
    }

    /// The server's answer choices, in the web app's order.
    public static let sources = [
        "friends_colleagues", "search", "social_x", "social_linkedin", "social_youtube", "social_github", "social_other",
        "blog_newsletter", "ai_assistant", "from_work", "event_conference", "dont_remember", "other",
    ]
    public static let roles = ["engineer", "product", "designer", "founder", "marketing", "writer", "research", "ops", "student", "other"]
    public static let useCases = [
        "ship_code", "manage_team", "personal_tasks", "plan_research", "write_publish", "automate_ops", "evaluate", "other",
    ]

    /// Fills the `…_skipped` flags for questions left unanswered, as the web form does on Continue.
    public func markingUnansweredSkipped() -> OnboardingQuestionnaire {
        var copy = self
        copy.sourceSkipped = source.isEmpty
        copy.roleSkipped = role == nil
        copy.useCaseSkipped = useCase.isEmpty
        return copy
    }
}

/// How onboarding ended, recorded with `POST /api/me/onboarding/complete`.
public struct OnboardingCompletionPath: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let full: OnboardingCompletionPath = "full"
    public static let runtimeSkipped: OnboardingCompletionPath = "runtime_skipped"
    public static let skipExisting: OnboardingCompletionPath = "skip_existing"
    public static let inviteAccept: OnboardingCompletionPath = "invite_accept"
}

/// An invitation addressed to the signed-in person (`GET /api/invitations`).
public struct MyInvitation: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var workspaceID: String
    public var workspaceName: String?
    public var inviterName: String?
    public var inviterEmail: String?
    public var role: MemberRole
    public var status: InvitationStatus
    public var createdAt: Date?
    public var expiresAt: Date?

    public init(
        id: String, workspaceID: String, workspaceName: String? = nil, inviterName: String? = nil,
        inviterEmail: String? = nil, role: MemberRole = .member, status: InvitationStatus = .pending,
        createdAt: Date? = nil, expiresAt: Date? = nil
    ) {
        self.id = id
        self.workspaceID = workspaceID
        self.workspaceName = workspaceName
        self.inviterName = inviterName
        self.inviterEmail = inviterEmail
        self.role = role
        self.status = status
        self.createdAt = createdAt
        self.expiresAt = expiresAt
    }

    enum CodingKeys: String, CodingKey {
        case id, role, status
        case workspaceID = "workspace_id"
        case workspaceName = "workspace_name"
        case inviterName = "inviter_name"
        case inviterEmail = "inviter_email"
        case createdAt = "created_at"
        case expiresAt = "expires_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        workspaceID = try c.decodeIfPresent(String.self, forKey: .workspaceID) ?? ""
        workspaceName = try c.decodeIfPresent(String.self, forKey: .workspaceName)
        inviterName = try c.decodeIfPresent(String.self, forKey: .inviterName)
        inviterEmail = try c.decodeIfPresent(String.self, forKey: .inviterEmail)
        role = try c.decodeIfPresent(MemberRole.self, forKey: .role) ?? .member
        status = try c.decodeIfPresent(InvitationStatus.self, forKey: .status) ?? .pending
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
        expiresAt = try c.decodeIfPresent(Date.self, forKey: .expiresAt)
    }

    /// Still answerable: pending and not past its expiry.
    public func isOpen(now: Date = Date()) -> Bool {
        status == .pending && (expiresAt.map { $0 > now } ?? true)
    }
}

/// What an invite link leads to, readable before joining (`GET /api/share-links/{code}`).
public struct ShareLinkPreview: Codable, Hashable, Sendable {
    public var workspaceName: String
    public var workspaceSlug: String?
    public var creatorName: String?
    public var role: MemberRole

    public init(workspaceName: String, workspaceSlug: String? = nil, creatorName: String? = nil, role: MemberRole = .member) {
        self.workspaceName = workspaceName
        self.workspaceSlug = workspaceSlug
        self.creatorName = creatorName
        self.role = role
    }

    enum CodingKeys: String, CodingKey {
        case role
        case workspaceName = "workspace_name"
        case workspaceSlug = "workspace_slug"
        case creatorName = "creator_name"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        workspaceName = try c.decodeIfPresent(String.self, forKey: .workspaceName) ?? ""
        workspaceSlug = try c.decodeIfPresent(String.self, forKey: .workspaceSlug)
        creatorName = try c.decodeIfPresent(String.self, forKey: .creatorName)
        role = try c.decodeIfPresent(MemberRole.self, forKey: .role) ?? .member
    }
}

/// `POST /api/share-links/join`.
public struct JoinShareLinkResponse: Codable, Hashable, Sendable {
    public var workspaceID: String
    public var workspaceSlug: String?

    public init(workspaceID: String, workspaceSlug: String? = nil) {
        self.workspaceID = workspaceID
        self.workspaceSlug = workspaceSlug
    }

    enum CodingKeys: String, CodingKey {
        case workspaceID = "workspace_id"
        case workspaceSlug = "workspace_slug"
    }
}

/// Deriving and checking workspace URLs the way the server does.
public enum WorkspaceSlug {
    /// `^[a-z0-9]+(?:-[a-z0-9]+)*$`, the server's rule.
    public static func isValid(_ slug: String) -> Bool {
        guard !slug.isEmpty, !slug.hasPrefix("-"), !slug.hasSuffix("-"), !slug.contains("--") else { return false }
        return slug.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" }
    }

    public static func isReserved(_ slug: String) -> Bool { reserved.contains(slug) }

    /// A slug suggestion from a workspace name: lowercase ASCII words joined by
    /// hyphens. Chinese names are romanised first on Apple platforms, as the
    /// web app does with pinyin; names with nothing to derive from give "".
    public static func suggestion(from name: String) -> String {
        var text = name
        #if canImport(Darwin)
            if text.unicodeScalars.contains(where: isHan) && !text.unicodeScalars.contains(where: isKana) {
                // Romanise runs of Han characters as whole words, like the web's pinyin step.
                text = romaniseHanRuns(text)
            }
        #endif
        var slug = ""
        var pendingHyphen = false
        for scalar in text.lowercased().unicodeScalars {
            if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) {
                if pendingHyphen && !slug.isEmpty { slug.append("-") }
                pendingHyphen = false
                slug.unicodeScalars.append(scalar)
            } else {
                pendingHyphen = true
            }
        }
        return slug
    }

    /// The issue prefix the server derives when none is sent: the slug's first
    /// four letters or digits, uppercased.
    public static func defaultIssuePrefix(for slug: String) -> String {
        String(slug.lowercased().unicodeScalars.filter { ("a"..."z").contains($0) || ("0"..."9").contains($0) }.prefix(4)).uppercased()
    }

    /// Letters and digits only, uppercase, at most 10, as the server accepts.
    public static func sanitizedIssuePrefix(_ input: String) -> String {
        String(input.uppercased().unicodeScalars.filter { ("A"..."Z").contains($0) || ("0"..."9").contains($0) }.prefix(10))
    }

    static func isHan(_ scalar: Unicode.Scalar) -> Bool {
        (0x3400...0x4DBF).contains(scalar.value) || (0x4E00...0x9FFF).contains(scalar.value)
            || (0xF900...0xFAFF).contains(scalar.value)
    }

    static func isKana(_ scalar: Unicode.Scalar) -> Bool {
        (0x3041...0x3096).contains(scalar.value) || (0x309B...0x30FF).contains(scalar.value)
            || (0xFF66...0xFF9F).contains(scalar.value)
    }

    #if canImport(Darwin)
        private static func romaniseHanRuns(_ text: String) -> String {
            var result = ""
            var run = ""
            func flush() {
                guard !run.isEmpty else { return }
                let latin = run.applyingTransform(.mandarinToLatin, reverse: false) ?? run
                let plain = latin.applyingTransform(.stripDiacritics, reverse: false) ?? latin
                result += " " + plain.replacingOccurrences(of: " ", with: "") + " "
                run = ""
            }
            for character in text {
                if character.unicodeScalars.allSatisfy(isHan) {
                    run.append(character)
                } else {
                    flush()
                    result.append(character)
                }
            }
            flush()
            return result
        }
    #endif
}
