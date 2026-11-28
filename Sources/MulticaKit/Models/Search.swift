import Foundation

/// Where a search hit matched.
public struct SearchMatchSource: OpenEnum {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let title: SearchMatchSource = "title"
    public static let description: SearchMatchSource = "description"
    public static let comment: SearchMatchSource = "comment"
}

/// An issue from `GET /api/issues/search`, with the text around the match.
public struct IssueSearchHit: Decodable, Hashable, Sendable, Identifiable {
    public var issue: Issue
    public var matchSource: SearchMatchSource
    public var snippet: String?

    public var id: String { issue.id }

    public init(issue: Issue, matchSource: SearchMatchSource = .title, snippet: String? = nil) {
        self.issue = issue
        self.matchSource = matchSource
        self.snippet = snippet
    }

    enum CodingKeys: String, CodingKey {
        case matchSource = "match_source"
        case snippet = "matched_snippet"
        case descriptionSnippet = "matched_description_snippet"
        case commentSnippet = "matched_comment_snippet"
    }

    public init(from decoder: any Decoder) throws {
        issue = try Issue(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        matchSource = try c.decodeIfPresent(SearchMatchSource.self, forKey: .matchSource) ?? .title
        let snippets = [
            try c.decodeIfPresent(String.self, forKey: .snippet),
            try c.decodeIfPresent(String.self, forKey: .commentSnippet),
            try c.decodeIfPresent(String.self, forKey: .descriptionSnippet),
        ]
        snippet = snippets.compactMap { $0 }.first { !$0.isEmpty }
    }
}

/// A project from `GET /api/projects/search`.
public struct ProjectSearchHit: Decodable, Hashable, Sendable, Identifiable {
    public var project: Project
    public var matchSource: SearchMatchSource
    public var snippet: String?

    public var id: String { project.id }

    public init(project: Project, matchSource: SearchMatchSource = .title, snippet: String? = nil) {
        self.project = project
        self.matchSource = matchSource
        self.snippet = snippet
    }

    enum CodingKeys: String, CodingKey {
        case matchSource = "match_source"
        case snippet = "matched_snippet"
    }

    public init(from decoder: any Decoder) throws {
        project = try Project(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        matchSource = try c.decodeIfPresent(SearchMatchSource.self, forKey: .matchSource) ?? .title
        snippet = try c.decodeIfPresent(String.self, forKey: .snippet)
    }
}

public struct IssueSearchHitsResponse: Decodable, Sendable {
    public var issues: [IssueSearchHit]
}

public struct ProjectSearchResponse: Decodable, Sendable {
    public var projects: [ProjectSearchHit]
}
