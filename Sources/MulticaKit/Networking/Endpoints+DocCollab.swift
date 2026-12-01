import Foundation

/// Doc discussions (`/api/docs/{id}/comments`) and live editing tickets.
///
/// Server rules (server/internal/handler/doc_comment.go): a discussion starts
/// with an anchored comment (a quote is required) and only people start one;
/// replies join the discussion of whatever they answer; only a discussion's
/// first comment is resolved or reopened, by people; only the author deletes
/// a comment, and deleting the first one deletes the discussion. Comments
/// cannot be edited.
extension APIClient {
    private struct CommentList: Decodable, Sendable {
        var comments: [Failable]?

        struct Failable: Decodable, Sendable {
            var comment: DocComment?
            init(from decoder: any Decoder) throws { comment = try? DocComment(from: decoder) }
        }
    }

    private struct CreateCommentBody: Encodable, Sendable {
        var content: String
        var parent_id: String?
        var anchor_quote: String?
        var anchor_prefix: String?
        var anchor_suffix: String?
    }

    private struct TicketBody: Encodable, Sendable {
        var state: Bool
    }

    /// Every comment on the doc. One unreadable comment is dropped, not the list.
    public func docComments(docID: String) async throws -> [DocComment] {
        let list: CommentList = try await get("/api/docs/\(docID)/comments")
        return (list.comments ?? []).compactMap(\.comment)
    }

    /// Starts a discussion on `anchor`.
    public func createDocDiscussion(docID: String, content: String, anchor: DocAnchor) async throws -> DocComment {
        try await post(
            "/api/docs/\(docID)/comments",
            body: CreateCommentBody(
                content: content, anchor_quote: anchor.quote, anchor_prefix: anchor.prefix, anchor_suffix: anchor.suffix))
    }

    /// Replies in the discussion `parentID` belongs to.
    public func replyToDocComment(docID: String, parentID: String, content: String) async throws -> DocComment {
        try await post("/api/docs/\(docID)/comments", body: CreateCommentBody(content: content, parent_id: parentID))
    }

    public func setDocDiscussionResolved(docID: String, commentID: String, resolved: Bool) async throws -> DocComment {
        try await post("/api/docs/\(docID)/comments/\(commentID)/\(resolved ? "resolve" : "reopen")")
    }

    public func deleteDocComment(docID: String, commentID: String) async throws {
        try await perform("DELETE", "/api/docs/\(docID)/comments/\(commentID)")
    }

    /// A ticket to join the doc's live session, with its saved Yjs state.
    public func docCollabTicket(docID: String, withState: Bool = true) async throws -> DocCollabTicket {
        try await post("/api/docs/\(docID)/collab-ticket", body: TicketBody(state: withState))
    }
}

extension ServerConfiguration {
    /// The co-editing service, next to realtime: `…/ws` → `…/collab`.
    public var collabURL: URL {
        var components = URLComponents(url: webSocketURL, resolvingAgainstBaseURL: false)!
        components.path = components.path.trimmingSuffix("/ws") + "/collab"
        return components.url!
    }
}
