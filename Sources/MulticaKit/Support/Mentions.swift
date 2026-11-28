import Foundation

/// Someone or something a comment can `@`-mention. Mentions are stored in
/// Markdown as `[@Name](mention://member/<user_id>)`, the format the web
/// editor writes and the server parses to notify people and wake agents.
public struct MentionCandidate: Hashable, Sendable, Identifiable {
    public var type: ActorType
    public var id: String
    public var name: String

    public init(type: ActorType, id: String, name: String) {
        self.type = type
        self.id = id
        self.name = name
    }

    public var markdown: String {
        let label = name.replacingOccurrences(of: "[", with: "(").replacingOccurrences(of: "]", with: ")")
        return "[@\(label)](mention://\(type.rawValue)/\(id))"
    }
}

public enum Mentions {
    /// The `@query` being typed at the end of `text`, if any. A mention
    /// starts at the beginning of the text or after whitespace and ends at
    /// the next whitespace, so e-mail addresses never trigger it.
    public static func activeQuery(in text: String) -> String? {
        guard let at = text.lastIndex(of: "@") else { return nil }
        if at > text.startIndex {
            let before = text[text.index(before: at)]
            guard before.isWhitespace || before == "(" else { return nil }
        }
        let query = text[text.index(after: at)...]
        guard !query.contains(where: \.isWhitespace), query.count <= 40 else { return nil }
        return String(query)
    }

    /// Candidates matching `query`, best first: name prefix, then word
    /// prefix, then substring. Agents come first on ties, like the web picker.
    public static func suggestions(for query: String, in candidates: [MentionCandidate], limit: Int = 8) -> [MentionCandidate] {
        let needle = query.lowercased()
        func rank(_ candidate: MentionCandidate) -> Int? {
            let name = candidate.name.lowercased()
            if needle.isEmpty || name.hasPrefix(needle) { return 0 }
            if name.split(separator: " ").contains(where: { $0.hasPrefix(needle) }) { return 1 }
            if name.contains(needle) { return 2 }
            return nil
        }
        func typeOrder(_ type: ActorType) -> Int {
            switch type {
            case .agent: 0
            case .squad: 1
            default: 2
            }
        }
        return
            candidates
            .compactMap { candidate in rank(candidate).map { (candidate, $0) } }
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
                if typeOrder(lhs.0.type) != typeOrder(rhs.0.type) { return typeOrder(lhs.0.type) < typeOrder(rhs.0.type) }
                return lhs.0.name.localizedCaseInsensitiveCompare(rhs.0.name) == .orderedAscending
            }
            .prefix(limit)
            .map(\.0)
    }

    /// Replaces the trailing `@query` with the candidate's mention link and a space.
    public static func insert(_ candidate: MentionCandidate, into text: String) -> String {
        guard activeQuery(in: text) != nil, let at = text.lastIndex(of: "@") else {
            return text + candidate.markdown + " "
        }
        return String(text[..<at]) + candidate.markdown + " "
    }

    /// Mention targets in a Markdown body, in order of appearance.
    public static func targets(in markdown: String) -> [ActorRef] {
        let pattern = #"\[@[^\]]*\]\(mention://([a-z_]+)/([^)\s]+)\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(markdown.startIndex..., in: markdown)
        return regex.matches(in: markdown, range: range).compactMap { match in
            guard let type = Range(match.range(at: 1), in: markdown), let id = Range(match.range(at: 2), in: markdown) else {
                return nil
            }
            return ActorRef(type: ActorType(rawValue: String(markdown[type])), id: String(markdown[id]))
        }
    }
}

extension WorkspaceDirectory {
    /// Everyone a comment can mention: active agents, squads and non-guest members.
    public var mentionCandidates: [MentionCandidate] {
        agents.filter { !$0.isArchived }.map { MentionCandidate(type: .agent, id: $0.id, name: $0.name) }
            + squads.map { MentionCandidate(type: .squad, id: $0.id, name: $0.name) }
            + members.map { MentionCandidate(type: .member, id: $0.userID, name: $0.name) }
    }
}
