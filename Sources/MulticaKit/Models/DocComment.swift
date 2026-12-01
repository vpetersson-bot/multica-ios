import Foundation

/// A comment in a discussion on a doc's text. The discussion's first comment
/// (no parent) carries the anchor: the quoted text and up to 64 characters of
/// context on each side, found again by text after every save. Replies hang
/// off the first comment, one level deep.
public struct DocComment: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var docID: String
    public var parentID: String?
    public var authorType: ActorType
    public var authorID: String
    public var content: String
    public var anchor: DocAnchor
    public var resolvedAt: Date?
    public var resolvedByType: ActorType?
    public var resolvedByID: String?
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: String, docID: String, parentID: String? = nil, authorType: ActorType = .member, authorID: String, content: String,
        anchor: DocAnchor = DocAnchor(quote: ""), resolvedAt: Date? = nil, resolvedByType: ActorType? = nil,
        resolvedByID: String? = nil, createdAt: Date = .distantPast, updatedAt: Date = .distantPast
    ) {
        self.id = id
        self.docID = docID
        self.parentID = parentID
        self.authorType = authorType
        self.authorID = authorID
        self.content = content
        self.anchor = anchor
        self.resolvedAt = resolvedAt
        self.resolvedByType = resolvedByType
        self.resolvedByID = resolvedByID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var isResolved: Bool { resolvedAt != nil }

    enum CodingKeys: String, CodingKey {
        case id, content
        case docID = "doc_id"
        case parentID = "parent_id"
        case authorType = "author_type"
        case authorID = "author_id"
        case anchorQuote = "anchor_quote"
        case anchorPrefix = "anchor_prefix"
        case anchorSuffix = "anchor_suffix"
        case resolvedAt = "resolved_at"
        case resolvedByType = "resolved_by_type"
        case resolvedByID = "resolved_by_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        docID = try c.decodeIfPresent(String.self, forKey: .docID) ?? ""
        parentID = try c.decodeIfPresent(String.self, forKey: .parentID)
        authorType = try c.decodeIfPresent(ActorType.self, forKey: .authorType) ?? .member
        authorID = try c.decodeIfPresent(String.self, forKey: .authorID) ?? ""
        content = try c.decodeIfPresent(String.self, forKey: .content) ?? ""
        anchor = DocAnchor(
            quote: try c.decodeIfPresent(String.self, forKey: .anchorQuote) ?? "",
            prefix: try c.decodeIfPresent(String.self, forKey: .anchorPrefix) ?? "",
            suffix: try c.decodeIfPresent(String.self, forKey: .anchorSuffix) ?? "")
        resolvedAt = try c.decodeIfPresent(Date.self, forKey: .resolvedAt)
        resolvedByType = try c.decodeIfPresent(ActorType.self, forKey: .resolvedByType)
        resolvedByID = try c.decodeIfPresent(String.self, forKey: .resolvedByID)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? .distantPast
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(docID, forKey: .docID)
        try c.encode(parentID, forKey: .parentID)
        try c.encode(authorType, forKey: .authorType)
        try c.encode(authorID, forKey: .authorID)
        try c.encode(content, forKey: .content)
        try c.encode(anchor.quote, forKey: .anchorQuote)
        try c.encode(anchor.prefix, forKey: .anchorPrefix)
        try c.encode(anchor.suffix, forKey: .anchorSuffix)
        try c.encode(resolvedAt, forKey: .resolvedAt)
        try c.encode(resolvedByType, forKey: .resolvedByType)
        try c.encode(resolvedByID, forKey: .resolvedByID)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
    }
}

/// A discussion: its first comment and the replies, in order.
public struct DocThread: Hashable, Sendable, Identifiable {
    public var root: DocComment
    public var replies: [DocComment]

    public var id: String { root.id }
    public var isResolved: Bool { root.isResolved }

    /// Discussions in creation order, each with its replies in order
    /// (`groupDocThreads`). Replies whose discussion is gone are dropped.
    public static func group(_ comments: [DocComment]) -> [DocThread] {
        let sorted = comments.sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
        var threads: [DocThread] = sorted.filter { $0.parentID == nil }.map { DocThread(root: $0, replies: []) }
        let index = Dictionary(uniqueKeysWithValues: threads.enumerated().map { ($1.root.id, $0) })
        for comment in sorted {
            if let parent = comment.parentID, let at = index[parent] { threads[at].replies.append(comment) }
        }
        return threads
    }
}

/// Where a discussion sits in a doc: the quoted text with some context on
/// each side, in the doc's rendered text (blocks separated by newlines).
public struct DocAnchor: Hashable, Sendable {
    public var quote: String
    public var prefix: String
    public var suffix: String

    /// The server keeps at most this many characters of context on each side.
    public static let contextLength = 64
    /// And at most this long a quote.
    public static let maxQuoteLength = 4000

    public init(quote: String, prefix: String = "", suffix: String = "") {
        self.quote = quote
        self.prefix = prefix
        self.suffix = suffix
    }

    /// The anchor for `range` (UTF-16 offsets) of `text`, or nil when the
    /// selection is only whitespace (`captureDocAnchor`).
    public init?(selecting range: Range<Int>, in text: String) {
        let units = Array(text.utf16)
        let lower = max(0, min(range.lowerBound, units.count))
        let upper = max(lower, min(range.upperBound, units.count))
        let quote = String(decoding: units[lower..<upper], as: UTF16.self)
        guard !quote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        self.quote = quote
        self.prefix = String(decoding: units[max(0, lower - Self.contextLength)..<lower], as: UTF16.self)
        self.suffix = String(decoding: units[upper..<min(units.count, upper + Self.contextLength)], as: UTF16.self)
    }

    /// Where the quote is in `text` (a UTF-16 offset), or nil when it is gone
    /// (`locateDocAnchor`): an occurrence whose context still matches wins,
    /// otherwise the only one, otherwise the one whose surroundings agree most.
    public func locate(in text: String) -> Int? {
        let haystack = Array(text.utf16)
        let needle = Array(quote.utf16)
        guard !needle.isEmpty, needle.count <= haystack.count else { return nil }
        var starts: [Int] = []
        var at = 0
        while at + needle.count <= haystack.count {
            if haystack[at] == needle[0], Array(haystack[at..<at + needle.count]) == needle { starts.append(at) }
            at += 1
        }
        guard starts.count > 1 else { return starts.first }
        let prefixUnits = Array(prefix.utf16)
        let suffixUnits = Array(suffix.utf16)
        var best = starts[0]
        var bestScore = -1
        for start in starts {
            let before = Array(haystack[max(0, start - prefixUnits.count)..<start])
            let end = start + needle.count
            let after = Array(haystack[end..<min(haystack.count, end + suffixUnits.count)])
            let score = Self.sharedSuffix(before, prefixUnits) + Self.sharedPrefix(after, suffixUnits)
            if score > bestScore {
                best = start
                bestScore = score
            }
        }
        return best
    }

    private static func sharedSuffix(_ a: [UInt16], _ b: [UInt16]) -> Int {
        var n = 0
        while n < a.count, n < b.count, a[a.count - 1 - n] == b[b.count - 1 - n] { n += 1 }
        return n
    }

    private static func sharedPrefix(_ a: [UInt16], _ b: [UInt16]) -> Int {
        var n = 0
        while n < a.count, n < b.count, a[n] == b[n] { n += 1 }
        return n
    }
}

/// Lets an editor join a doc's live session. `enabled` is false when the
/// server runs without the collaboration service.
public struct DocCollabTicket: Decodable, Hashable, Sendable {
    public var enabled: Bool
    public var token: String
    /// The session's name, `doc:<id>`.
    public var document: String
    public var expiresAt: Date?
    /// Base64 Yjs state saved with the doc's current revision, when the live
    /// session would load it unchanged.
    public var state: String?

    public init(enabled: Bool, token: String = "", document: String = "", expiresAt: Date? = nil, state: String? = nil) {
        self.enabled = enabled
        self.token = token
        self.document = document
        self.expiresAt = expiresAt
        self.state = state
    }

    enum CodingKeys: String, CodingKey {
        case enabled, token, document, state
        case expiresAt = "expires_at"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        token = try c.decodeIfPresent(String.self, forKey: .token) ?? ""
        document = try c.decodeIfPresent(String.self, forKey: .document) ?? ""
        expiresAt = try? c.decodeIfPresent(Date.self, forKey: .expiresAt)
        state = try c.decodeIfPresent(String.self, forKey: .state)
        if enabled && (token.isEmpty || document.isEmpty) { enabled = false }
    }
}
